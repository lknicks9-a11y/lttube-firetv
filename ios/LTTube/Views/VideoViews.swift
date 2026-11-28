import SwiftUI

/// Generic loader for "a feed with more pages".
@MainActor
final class FeedModel: ObservableObject {
    @Published var items: [Item] = []
    @Published var sections: [Shelf] = []
    @Published var loading = false
    @Published var error: String?
    private var token: String?
    private var loadingMore = false
    let first: () async throws -> Feed
    let more: (String) async throws -> Feed

    init(first: @escaping () async throws -> Feed, more: @escaping (String) async throws -> Feed = { try await YT.shared.feedMore($0) }) {
        self.first = first
        self.more = more
    }

    func load() async {
        loading = true
        error = nil
        do {
            let f = try await first()
            items = f.items
            sections = f.sections
            token = f.continuation
        } catch { self.error = error.localizedDescription }
        loading = false
    }

    func loadMore() {
        guard let t = token, !loadingMore else { return }
        loadingMore = true
        Task {
            if let f = try? await more(t) {
                let have = Set(items.map(\.uid))
                items += f.items.filter { !have.contains($0.uid) }
                token = f.continuation
            } else { token = nil }
            loadingMore = false
        }
    }
}

struct SearchButton: View {
    var body: some View {
        NavigationLink(value: Route.search("")) { Image(systemName: "magnifyingglass") }
    }
}

// MARK: - Home

struct HomeView: View {
    @EnvironmentObject var auth: AuthStore
    @StateObject private var m = FeedModel(first: {
        let f = try await YT.shared.home()
        if f.items.isEmpty, AuthStore.shared.signedIn { return try await YT.shared.subscriptions() }
        return f
    })
    @State private var cw = Library.continueWatching

    var body: some View {
        ScrollView {
            if !auth.signedIn { SignInPrompt() }
            if !cw.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Continue watching").font(.title3.bold()).padding(.horizontal)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 12) {
                            ForEach(cw, id: \.item.id) { p in
                                ItemLink(item: p.item) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Thumb(url: p.item.thumbURL).overlay(alignment: .bottomLeading) {
                                            GeometryReader { g in Rectangle().fill(accent).frame(width: g.size.width * min(1, p.position / max(1, p.duration)), height: 4) }.frame(height: 4)
                                        }
                                        Text(p.item.title).font(.caption.weight(.semibold)).lineLimit(2)
                                    }.frame(width: 220)
                                }
                            }
                        }.padding(.horizontal)
                    }
                }.padding(.top, 8)
            }
            if m.loading && m.items.isEmpty { LoadingView() }
            else if let e = m.error, m.items.isEmpty { ErrorView(message: e) { Task { await m.load() } } }
            else { ItemList(items: m.items, onReachEnd: m.loadMore).padding(.top, 10) }
        }
        .background(NeonBackground())
        .navigationTitle("LTTube")
        .toolbar { ToolbarItem(placement: .primaryAction) { SearchButton() } }
        .refreshable { await m.load() }
        .task { if m.items.isEmpty { await m.load() } }
        .onAppear { cw = Library.continueWatching }
    }
}

// MARK: - Subscriptions

struct SubscriptionsView: View {
    @EnvironmentObject var auth: AuthStore
    @StateObject private var m = FeedModel(first: { try await YT.shared.subscriptions() })
    @State private var channels: [Item] = []

    var body: some View {
        ScrollView {
            if !auth.signedIn { SignInPrompt(text: "Sign in to see videos from the channels you subscribe to.") }
            else {
                if !channels.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 14) {
                            NavigationLink(value: Route.channels) {
                                VStack { Circle().fill(Color.white.opacity(0.1)).frame(width: 58, height: 58).overlay(Text("All").bold()); Text("\(channels.count)").font(.caption2).foregroundStyle(.secondary) }
                            }.buttonStyle(.plain)
                            ForEach(channels.prefix(40)) { c in
                                NavigationLink(value: Route.channel(c.id)) {
                                    VStack(spacing: 4) { Avatar(url: c.thumbURL, size: 58); Text(c.title).font(.caption2).lineLimit(1).frame(width: 66) }
                                }.buttonStyle(.plain)
                            }
                        }.padding(.horizontal)
                    }.padding(.vertical, 8)
                }
                if m.loading && m.items.isEmpty { LoadingView() }
                else if let e = m.error, m.items.isEmpty { ErrorView(message: e) { Task { await m.load() } } }
                else { ItemList(items: m.items, onReachEnd: m.loadMore) }
            }
        }
        .background(NeonBackground())
        .navigationTitle("Subscriptions")
        .toolbar { ToolbarItem(placement: .primaryAction) { SearchButton() } }
        .refreshable { await m.load() }
        .task {
            guard auth.signedIn else { return }
            if m.items.isEmpty { await m.load() }
            if channels.isEmpty { channels = (try? await YT.shared.subscribedChannels()) ?? [] }
        }
    }
}

struct ChannelsListView: View {
    @State private var channels: [Item] = []
    @State private var q = ""
    var body: some View {
        List(channels.filter { q.isEmpty || $0.title.localizedCaseInsensitiveContains(q) }) { c in
            NavigationLink(value: Route.channel(c.id)) { HStack { Avatar(url: c.thumbURL, size: 40); Text(c.title) } }
        }
        .listStyle(.plain)
        .searchable(text: $q)
        .navigationTitle("Subscribed channels")
        .task { if channels.isEmpty { channels = (try? await YT.shared.subscribedChannels()) ?? [] } }
    }
}

// MARK: - Search

struct SearchFilter { let key: String?; let label: String }

struct SearchView: View {
    static let filters = [SearchFilter(key: nil, label: "All"), SearchFilter(key: "video", label: "Videos"), SearchFilter(key: "shorts", label: "Shorts"),
                          SearchFilter(key: "channel", label: "Channels"), SearchFilter(key: "playlist", label: "Playlists")]
    var initial: String = ""
    @State private var q = ""
    @State private var submitted = ""
    @State private var filter: String? = nil
    @State private var suggestions: [String] = []
    @State private var items: [Item] = []
    @State private var token: String?
    @State private var loading = false
    @State private var recent = Library.recentSearches

    var body: some View {
        ScrollView {
            if submitted.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(q.isEmpty ? recent : suggestions, id: \.self) { s in
                        Button { run(s) } label: {
                            HStack { Image(systemName: q.isEmpty ? "clock.arrow.circlepath" : "magnifyingglass").foregroundStyle(.secondary); Text(s); Spacer() }
                                .padding(.vertical, 12).padding(.horizontal)
                        }.buttonStyle(.plain)
                        Divider().padding(.leading)
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(Self.filters, id: \.label) { f in
                            Button(f.label) { filter = f.key; run(submitted) }
                                .buttonStyle(.bordered).tint(filter == f.key ? accent : .gray)
                        }
                    }.padding(.horizontal)
                }.padding(.vertical, 6)
                if loading && items.isEmpty { LoadingView() }
                else if items.isEmpty { Text("No results").foregroundStyle(.secondary).padding(40) }
                else { ItemList(items: items, compact: true, onReachEnd: loadMore) }
            }
        }
        .navigationTitle("Search")
        .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search YouTube")
        .onSubmit(of: .search) { run(q) }
        .onChange(of: q) { v in
            if v != submitted { submitted = "" }
            Task { suggestions = await YT.shared.suggestions(v) }
        }
        .onAppear { if !initial.isEmpty && submitted.isEmpty { q = initial; run(initial) } }
    }

    func run(_ s: String) {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        q = t
        submitted = t
        recent = [t] + recent.filter { $0 != t }
        Library.recentSearches = recent
        loading = true
        items = []
        Task {
            if let f = try? await YT.shared.search(t, filter: filter) { items = f.items; token = f.continuation }
            loading = false
        }
    }

    func loadMore() {
        guard let t = token else { return }
        token = nil
        Task { if let f = try? await YT.shared.searchMore(t) { items += f.items; token = f.continuation } }
    }
}

// MARK: - Watch

struct WatchView: View {
    @State var item: Item
    @EnvironmentObject var app: AppState
    @EnvironmentObject var auth: AuthStore
    @EnvironmentObject var player: PlayerManager
    @Environment(\.dismiss) private var dismiss
    @State private var details: VideoDetails?
    @State private var showDesc = false
    @State private var showComments = false
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                ZStack {
                    Color.black
                    VideoPlayerView(player: player.player)
                    if player.loading && player.current?.id == item.id { ProgressView().tint(.white) }
                    if let e = player.error, player.current?.id == item.id {
                        VStack(spacing: 10) {
                            Text(e).font(.footnote).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.8))
                            Button("Retry") { player.playVideo(item) }.buttonStyle(.bordered)
                        }.padding()
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                ScrollView { info }
            }
            .background(neonBG.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "chevron.down") } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { player.mode = .music; app.flash("Playing as audio"); dismiss() } label: { Label("Listen as audio", systemImage: "headphones") }
                        ShareLink(item: URL(string: "https://youtu.be/\(item.id)")!) { Label("Share", systemImage: "square.and.arrow.up") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
        .task(id: item.id) {
            if player.current?.id != item.id || player.mode != .video { player.playVideo(item) }
            details = nil
            details = try? await YT.shared.next(item.id)
        }
        .onReceive(NotificationCenter.default.publisher(for: .videoEnded)) { _ in playNextVideo() }
        .sheet(isPresented: $showComments) { if let t = details?.commentsToken { CommentsView(token: t) } }
    }

    @ViewBuilder var info: some View {
        let d = details
        VStack(alignment: .leading, spacing: 14) {
            Text(d?.title ?? item.title).font(.headline)
            Text([d?.views ?? "", d?.published ?? ""].filter { !$0.isEmpty }.joined(separator: " • ")).font(.caption).foregroundStyle(.secondary)
            if let d {
                HStack(spacing: 10) {
                    Button { path.append(Route.channel(d.channelId)) } label: {
                        HStack(spacing: 10) {
                            Avatar(url: URL(string: d.channelThumb), size: 38)
                            VStack(alignment: .leading) { Text(d.channel).font(.subheadline.bold()); Text(d.subscribers).font(.caption).foregroundStyle(.secondary) }
                        }
                    }.buttonStyle(.plain)
                    Spacer()
                    SubscribeButton(channelId: d.channelId, subscribed: d.subscribed)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        RateButtons(videoId: item.id, liked: d.liked, disliked: d.disliked, likes: d.likes)
                        Button { if requireSignIn() { app.addToPlaylist = item } } label: { Label("Save", systemImage: "text.badge.plus") }.buttonStyle(.bordered)
                        Button { showComments = true } label: { Label("Comments", systemImage: "text.bubble") }.buttonStyle(.bordered).disabled(d.commentsToken == nil)
                        ShareLink(item: URL(string: "https://youtu.be/\(item.id)")!) { Label("Share", systemImage: "square.and.arrow.up") }.buttonStyle(.bordered)
                    }
                }
                if !d.description.isEmpty {
                    Button { withAnimation { showDesc.toggle() } } label: {
                        Text(d.description).font(.footnote).lineLimit(showDesc ? nil : 3).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12).background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain)
                }
                Text("Up next").font(.headline).padding(.top, 6)
                ForEach(d.related) { r in
                    Button { item = r } label: { VideoRow(item: r) }.buttonStyle(.plain)
                }
            } else {
                LoadingView()
            }
        }.padding()
    }

    func requireSignIn() -> Bool {
        if auth.signedIn { return true }
        app.flash("Sign in first (You tab)")
        return false
    }

    func playNextVideo() {
        guard player.current?.id == item.id else { return }
        if let i = app.watchQueue.firstIndex(where: { $0.id == item.id }), i + 1 < app.watchQueue.count {
            item = app.watchQueue[i + 1]
        } else if UserDefaults.standard.object(forKey: "autoplay") as? Bool ?? true, let r = details?.related.first {
            item = r
        }
    }
}

struct SubscribeButton: View {
    let channelId: String
    @State var subscribed: Bool
    @EnvironmentObject var app: AppState
    @EnvironmentObject var auth: AuthStore
    var body: some View {
        Button {
            guard auth.signedIn else { app.flash("Sign in first (You tab)"); return }
            let want = !subscribed
            subscribed = want
            Task {
                do { try await YT.shared.subscribe(channelId, want); app.flash(want ? "Subscribed" : "Unsubscribed") }
                catch { subscribed = !want; app.flash(error.localizedDescription) }
            }
        } label: { Text(subscribed ? "Subscribed" : "Subscribe").font(.subheadline.bold()).padding(.horizontal, 6) }
            .buttonStyle(.borderedProminent)
            .tint(subscribed ? .gray.opacity(0.4) : .white)
            .foregroundStyle(subscribed ? .white : .black)
    }
}

struct RateButtons: View {
    let videoId: String
    @State var liked: Bool
    @State var disliked: Bool
    let likes: String
    @EnvironmentObject var app: AppState
    @EnvironmentObject var auth: AuthStore
    var body: some View {
        HStack(spacing: 0) {
            Button { rate(liked ? "none" : "like") } label: { Label(likes.isEmpty ? "Like" : likes, systemImage: liked ? "hand.thumbsup.fill" : "hand.thumbsup") }
            Divider().frame(height: 18)
            Button { rate(disliked ? "none" : "dislike") } label: { Image(systemName: disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown") }
        }.buttonStyle(.bordered)
    }
    func rate(_ a: String) {
        guard auth.signedIn else { app.flash("Sign in first (You tab)"); return }
        let (pl, pd) = (liked, disliked)
        liked = a == "like"; disliked = a == "dislike"
        Task {
            do { try await YT.shared.rate(videoId, a); if a == "like" { app.flash("Added to Liked videos") } }
            catch { liked = pl; disliked = pd; app.flash(error.localizedDescription) }
        }
    }
}

struct CommentsView: View {
    let token: String
    @State private var comments: [Comment] = []
    @State private var next: String?
    @State private var loading = true
    var body: some View {
        NavigationStack {
            List {
                ForEach(comments) { c in
                    HStack(alignment: .top, spacing: 10) {
                        Avatar(url: URL(string: c.avatar), size: 32)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(c.author)  ").font(.caption.bold()) + Text(c.published).font(.caption).foregroundColor(.secondary)
                            Text(c.text).font(.subheadline)
                            if !c.likes.isEmpty { Label(c.likes, systemImage: "hand.thumbsup").font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                    .onAppear { if c.id == comments.last?.id { more() } }
                }
                if loading { ProgressView().frame(maxWidth: .infinity) }
            }
            .listStyle(.plain)
            .navigationTitle("Comments")
            .navigationBarTitleDisplayMode(.inline)
            .task { await load(token) }
        }
        .presentationDetents([.medium, .large])
    }
    func load(_ t: String) async {
        loading = true
        if let (c, n) = try? await YT.shared.comments(t) { comments += c; next = n }
        loading = false
    }
    func more() { guard let n = next else { return }; next = nil; Task { await load(n) } }
}

// MARK: - Channel

struct ChannelView: View {
    let id: String
    @State private var page: ChannelPage?
    @State private var feed = Feed()
    @State private var tab = ""
    @State private var tabItems: [Item] = []
    @State private var token: String?
    @State private var error: String?

    var body: some View {
        ScrollView {
            if let p = page {
                VStack(alignment: .leading, spacing: 12) {
                    if let u = URL(string: p.banner), !p.banner.isEmpty {
                        AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { Color.white.opacity(0.05) }
                            .frame(height: 100).clipped().clipShape(RoundedRectangle(cornerRadius: 12)).padding(.horizontal)
                    }
                    HStack(spacing: 14) {
                        Avatar(url: URL(string: p.avatar), size: 76)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.title).font(.title2.bold())
                            Text(p.handle).font(.subheadline.weight(.medium))
                            Text(p.stats).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }.padding(.horizontal)
                    if !p.description.isEmpty { Text(p.description).font(.footnote).foregroundStyle(.secondary).lineLimit(2).padding(.horizontal) }
                    SubscribeButton(channelId: id, subscribed: p.subscribed).padding(.horizontal)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 18) {
                            ForEach(p.tabs.filter { !["Search", "Store", "Community", "Courses"].contains($0.name) }, id: \.name) { t in
                                Button { select(t.name, t.params) } label: {
                                    VStack(spacing: 6) { Text(t.name).font(.subheadline.bold()).foregroundStyle(tab == t.name ? .primary : .secondary)
                                        Rectangle().fill(tab == t.name ? Color.primary : .clear).frame(height: 2) }
                                }.buttonStyle(.plain)
                            }
                        }.padding(.horizontal)
                    }
                    Divider()
                    if tab.isEmpty || tab == "Home" {
                        ForEach(feed.sections) { s in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(s.title).font(.headline).padding(.horizontal)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(alignment: .top, spacing: 12) {
                                        ForEach(s.items) { it in ItemLink(item: it, queue: s.items) { it.kind == .short ? AnyView(ShortCard(item: it)) : AnyView(VideoCard(item: it).frame(width: 240)) } }
                                    }.padding(.horizontal)
                                }
                            }
                        }
                        if feed.sections.isEmpty { ItemList(items: feed.items, compact: true) }
                    } else if tabItems.isEmpty {
                        LoadingView()
                    } else if tab == "Shorts" {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                            ForEach(tabItems) { it in ItemLink(item: it) { ShortCard(item: it).frame(maxWidth: .infinity) } }
                        }.padding(.horizontal)
                    } else {
                        ItemList(items: tabItems, compact: true, onReachEnd: more)
                    }
                }
            } else if let e = error { ErrorView(message: e) { Task { await load() } } }
            else { LoadingView() }
        }
        .navigationTitle(page?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .task { if page == nil { await load() } }
    }

    func load() async {
        do { let (p, f) = try await YT.shared.channel(id); page = p; feed = f }
        catch { self.error = error.localizedDescription }
    }

    func select(_ name: String, _ params: String) {
        tab = name
        tabItems = []
        guard name != "Home" else { return }
        Task {
            if let f = try? await YT.shared.channelTab(id, params: params) { tabItems = f.items; token = f.continuation }
        }
    }

    func more() {
        guard let t = token else { return }
        token = nil
        Task { if let f = try? await YT.shared.feedMore(t) { tabItems += f.items; token = f.continuation } }
    }
}

// MARK: - Playlist

struct PlaylistView: View {
    let id: String
    @EnvironmentObject var app: AppState
    @State private var page: ListPage?
    @State private var error: String?

    var body: some View {
        ScrollView {
            if let p = page {
                VStack(alignment: .leading, spacing: 12) {
                    Thumb(url: URL(string: p.thumb.isEmpty ? (p.items.first?.thumbURL?.absoluteString ?? "") : p.thumb), corner: 16).padding(.horizontal)
                    Text(p.title).font(.title2.bold()).padding(.horizontal)
                    if !p.subtitle.isEmpty { Text(p.subtitle).font(.subheadline).foregroundStyle(.secondary).padding(.horizontal) }
                    HStack(spacing: 12) {
                        Button { if let f = p.items.first { app.watch(f, queue: p.items) } } label: { Label("Play all", systemImage: "play.fill").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black)
                        Button { PlayerManager.shared.playSongs(p.items, radio: false); app.showNowPlaying = true } label: { Label("Listen", systemImage: "headphones").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered)
                    }.padding(.horizontal)
                    ItemList(items: p.items, compact: true, onReachEnd: more)
                }
            } else if let e = error { ErrorView(message: e) { Task { await load() } } }
            else { LoadingView() }
        }
        .background(NeonBackground())
        .navigationBarTitleDisplayMode(.inline)
        .task { if page == nil { await load() } }
    }

    func load() async {
        do { page = try await YT.shared.playlist(id) } catch { self.error = error.localizedDescription }
    }

    func more() {
        guard let t = page?.continuation else { return }
        page?.continuation = nil
        Task { if let f = try? await YT.shared.feedMore(t) { page?.items += f.items.filter { $0.kind == .video }; page?.continuation = f.continuation } }
    }
}

// MARK: - You

struct YouView: View {
    @EnvironmentObject var auth: AuthStore
    @EnvironmentObject var app: AppState
    @State private var history: [Item] = []
    @State private var playlists: [Item] = []
    @State private var accounts: [Account] = []
    @State private var showSwitch = false
    @State private var cw = Library.continueWatching

    var body: some View {
        ScrollView {
            if !auth.signedIn {
                SignInPrompt()
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 16) {
                        Avatar(url: URL(string: auth.accountPhoto), size: 72)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(auth.accountName.isEmpty ? "You" : auth.accountName).font(.title2.bold())
                            Text(auth.accountHandle).foregroundStyle(.secondary)
                            Button("Switch channel") { showSwitch = true }.font(.footnote.bold())
                        }
                    }.padding(.horizontal)

                    if !cw.isEmpty { shelf("Continue watching", cw.map(\.item), route: nil) }
                    shelf("History", history, route: .history)

                    VStack(alignment: .leading, spacing: 0) {
                        Text("Playlists").font(.title3.bold()).padding(.horizontal).padding(.bottom, 6)
                        playlistRow("Liked videos", "hand.thumbsup.fill", "LL")
                        playlistRow("Watch later", "clock.fill", "WL")
                        ForEach(playlists) { p in
                            NavigationLink(value: Route.playlist(p.id)) {
                                HStack(spacing: 14) { Thumb(url: p.thumbURL, corner: 8).frame(width: 90); VStack(alignment: .leading) { Text(p.title).font(.subheadline.bold()); Text(p.subtitle).font(.caption).foregroundStyle(.secondary) }; Spacer() }
                                    .padding(.horizontal).padding(.vertical, 6)
                            }.buttonStyle(.plain)
                        }
                    }
                    NavigationLink(value: Route.channels) { Label("Subscribed channels", systemImage: "person.2.fill").padding(.horizontal) }
                }.padding(.vertical)
            }
        }
        .background(NeonBackground())
        .navigationTitle("You")
        .toolbar { ToolbarItem(placement: .primaryAction) { NavigationLink(value: Route.settings) { Image(systemName: "gearshape") } } }
        .refreshable { await load() }
        .task { await load() }
        .onAppear { cw = Library.continueWatching }
        .confirmationDialog("Switch channel", isPresented: $showSwitch) {
            ForEach(accounts) { a in
                Button((a.selected ? "✓ " : "") + a.name + (a.handle.isEmpty ? "" : " (\(a.handle))")) {
                    YT.shared.pageId = a.pageId
                    Task { await auth.refreshAccount(); app.reloadAll() }
                }
            }
        }
    }

    func load() async {
        guard auth.signedIn else { return }
        let h = try? await YT.shared.history()
        history = Array((h?.items ?? []).prefix(15))
        playlists = (try? await YT.shared.myPlaylists()) ?? []
        accounts = (try? await YT.shared.accounts()) ?? []
    }

    @ViewBuilder func shelf(_ title: String, _ items: [Item], route: Route?) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(title).font(.title3.bold())
                    Spacer()
                    if let route { NavigationLink("View all", value: route).font(.footnote.bold()) }
                }.padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(items) { it in ItemLink(item: it) { VStack(alignment: .leading, spacing: 6) { Thumb(url: it.thumbURL); Text(it.title).font(.caption.weight(.semibold)).lineLimit(2) }.frame(width: 180) } }
                    }.padding(.horizontal)
                }
            }
        }
    }

    func playlistRow(_ title: String, _ icon: String, _ id: String) -> some View {
        NavigationLink(value: Route.playlist(id)) {
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)).frame(width: 90, height: 51).overlay(Image(systemName: icon).foregroundStyle(accent))
                Text(title).font(.subheadline.bold())
                Spacer()
            }.padding(.horizontal).padding(.vertical, 6)
        }.buttonStyle(.plain)
    }
}

struct HistoryView: View {
    @StateObject private var m = FeedModel(first: { try await YT.shared.history() })
    var body: some View {
        ScrollView { if m.loading && m.items.isEmpty { LoadingView() } else { ItemList(items: m.items, compact: true, onReachEnd: m.loadMore) } }
            .navigationTitle("History")
            .task { if m.items.isEmpty { await m.load() } }
    }
}

struct SettingsView: View {
    @EnvironmentObject var auth: AuthStore
    @EnvironmentObject var app: AppState
    @AppStorage("sponsorblock") private var sponsorblock = true
    @AppStorage("autoplay") private var autoplay = true

    var body: some View {
        Form {
            Section("Account") {
                if auth.signedIn {
                    HStack { Avatar(url: URL(string: auth.accountPhoto), size: 40); VStack(alignment: .leading) { Text(auth.accountName); Text(auth.accountHandle).font(.caption).foregroundStyle(.secondary) } }
                    Button("Sign out", role: .destructive) { auth.signOut(); YT.shared.pageId = nil; app.reloadAll() }
                } else {
                    Button("Sign in with Google") { app.showSignIn = true }
                }
            }
            Section(footer: Text("SponsorBlock skips sponsor reads, self-promotion and \"subscribe\" reminders inside videos using community-submitted timestamps.")) {
                Toggle("Skip sponsors (SponsorBlock)", isOn: $sponsorblock)
                Toggle("Autoplay next video", isOn: $autoplay)
            }
            Section("About") {
                Text("LTTube for iPhone. Ad-free YouTube and YouTube Music using your own account.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Settings")
    }
}
