import SwiftUI

// MARK: - Shared music bits

struct ArtTile: View {
    let item: Item
    var size: CGFloat = 160
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AsyncImage(url: item.thumbURL) { $0.resizable().scaledToFill() } placeholder: {
                ZStack { LinearGradient(colors: [accent.opacity(0.6), .gray.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing); Image(systemName: "music.note").font(.largeTitle) }
            }
            .frame(width: size, height: size)
            .clipShape(item.kind == .artist ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 8, style: .continuous)))
            .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
            Text(item.title).font(.subheadline.weight(.medium)).lineLimit(1)
            Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: size, alignment: item.kind == .artist ? .center : .leading)
    }
}

/// The "•••" song actions (also used for long-press).
struct SongMenuItems: View {
    let song: Item
    var ownedPlaylist: String? = nil
    var onRemoved: (() -> Void)? = nil
    @EnvironmentObject var app: AppState
    @EnvironmentObject var player: PlayerManager

    var body: some View {
        Button { player.playNext(song); app.flash("Playing next") } label: { Label("Play Next", systemImage: "text.insert") }
        Button { player.addToQueue(song); app.flash("Added to queue") } label: { Label("Add to Queue", systemImage: "text.append") }
        Button { app.addToPlaylist = song } label: { Label("Add to Playlist…", systemImage: "text.badge.plus") }
        Button {
            Task { do { try await YT.shared.rate(song.id, "like"); app.flash("Added to Liked Songs") } catch { app.flash(error.localizedDescription) } }
        } label: { Label("Love", systemImage: "heart") }
        if !song.artistId.isEmpty {
            Button { app.showNowPlaying = false; app.pendingRoute = .artist(song.artistId) } label: { Label("Go to Artist", systemImage: "music.mic") }
        }
        Button { app.showNowPlaying = false; app.watch(song) } label: { Label("Watch Video", systemImage: "play.rectangle") }
        if let pl = ownedPlaylist {
            Button(role: .destructive) {
                Task {
                    do { try await YT.shared.removeFromPlaylist(pl, song.id); onRemoved?(); app.flash("Removed from playlist") }
                    catch { app.flash(error.localizedDescription) }
                }
            } label: { Label("Remove from this Playlist", systemImage: "minus.circle") }
        }
    }
}

struct SongRow: View {
    let song: Item
    var number: Int? = nil
    var ownedPlaylist: String? = nil
    var onRemoved: (() -> Void)? = nil
    var onTap: () -> Void
    @EnvironmentObject var player: PlayerManager

    var body: some View {
        let playing = player.current?.id == song.id
        HStack(spacing: 12) {
            if let number {
                Text("\(number)").font(.subheadline).foregroundStyle(playing ? accent : .secondary).frame(width: 26, alignment: .trailing)
            } else {
                AsyncImage(url: song.thumbURL) { $0.resizable().scaledToFill() } placeholder: { Color.white.opacity(0.08) }
                    .frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 6))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).font(.subheadline).foregroundStyle(playing ? accent : .primary).lineLimit(1)
                Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Menu { SongMenuItems(song: song, ownedPlaylist: ownedPlaylist, onRemoved: onRemoved) } label: {
                Image(systemName: "ellipsis").foregroundStyle(accent).frame(width: 34, height: 34).contentShape(Rectangle())
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .contextMenu { SongMenuItems(song: song, ownedPlaylist: ownedPlaylist, onRemoved: onRemoved) }
    }
}

struct MusicShelfView: View {
    let shelf: Shelf
    var big = false
    @EnvironmentObject var player: PlayerManager

    var body: some View {
        let songs = shelf.items.filter { $0.kind == .song }
        VStack(alignment: .leading, spacing: 10) {
            if !shelf.title.isEmpty { Text(shelf.title).font(.title2.bold()).padding(.horizontal) }
            if songs.count >= 4 && songs.count == shelf.items.count && !big {
                // Song lists show as columns of rows, like Apple Music.
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHGrid(rows: Array(repeating: GridItem(.fixed(58), spacing: 4), count: 4), spacing: 18) {
                        ForEach(Array(songs.prefix(20).enumerated()), id: \.element.id) { i, s in
                            SongRow(song: s) { player.playSongs(songs, at: i) }.frame(width: 300)
                        }
                    }.padding(.horizontal)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(shelf.items) { it in
                            if it.kind == .song {
                                Button { player.playSongs(songs, at: songs.firstIndex(of: it) ?? 0) } label: { ArtTile(item: it, size: big ? 260 : 160) }
                                    .buttonStyle(.plain)
                                    .contextMenu { SongMenuItems(song: it) }
                            } else {
                                NavigationLink(value: route(for: it)) { ArtTile(item: it, size: big ? 260 : 160) }.buttonStyle(.plain)
                            }
                        }
                    }.padding(.horizontal)
                }
            }
        }
    }

    func route(for it: Item) -> Route {
        switch it.kind {
        case .album: return .album(it.id)
        case .artist: return .artist(it.id)
        default: return .musicPlaylist(it.id)
        }
    }
}

// MARK: - Listen Now

struct MusicHomeView: View {
    @EnvironmentObject var auth: AuthStore
    @EnvironmentObject var app: AppState
    @State private var shelves: [Shelf] = []
    @State private var error: String?
    @State private var loading = true
    @State private var recent = Library.recentlyPlayed

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        libChip("Playlists", "music.note.list", "playlists")
                        libChip("Artists", "music.mic", "artists")
                        libChip("Albums", "square.stack", "albums")
                        NavigationLink(value: Route.musicPlaylist("LM")) { chipLabel("Liked Songs", "heart.fill") }.buttonStyle(.plain)
                        libChip("Recently Played", "clock", "recent")
                    }.padding(.horizontal)
                }
                if !auth.signedIn { SignInPrompt(text: "Sign in to get your YouTube Music library, mixes and liked songs.") }
                if loading && shelves.isEmpty { LoadingView() }
                else if let e = error, shelves.isEmpty { ErrorView(message: e) { Task { await load() } } }
                ForEach(Array(shelves.enumerated()), id: \.element.id) { i, s in
                    MusicShelfView(shelf: s, big: i == 0)
                    if i == 0 && !recent.isEmpty { MusicShelfView(shelf: Shelf(title: "Recently Played", items: Array(recent.prefix(15)))) }
                }
            }.padding(.vertical)
        }
        .navigationTitle("Listen Now")
        .toolbar { ToolbarItem(placement: .primaryAction) { NavigationLink(value: Route.musicSearch) { Image(systemName: "magnifyingglass") } } }
        .refreshable { await load() }
        .task { if shelves.isEmpty { await load() } }
        .onAppear { recent = Library.recentlyPlayed }
        .modifier(PendingRouteHandler())
    }

    func libChip(_ t: String, _ icon: String, _ kind: String) -> some View {
        NavigationLink(value: Route.musicLibrary(kind)) { chipLabel(t, icon) }.buttonStyle(.plain)
    }
    func chipLabel(_ t: String, _ icon: String) -> some View {
        Label(t, systemImage: icon).font(.subheadline.weight(.semibold)).foregroundStyle(accent)
            .padding(.horizontal, 14).padding(.vertical, 9).background(Color.white.opacity(0.08), in: Capsule())
    }

    func load() async {
        loading = true
        do { shelves = try await YT.shared.musicHome(); error = nil } catch { self.error = error.localizedDescription }
        loading = false
    }
}

/// Lets menus elsewhere (e.g. Now Playing → Go to Artist) push a screen on the Music tab.
struct PendingRouteHandler: ViewModifier {
    @EnvironmentObject var app: AppState
    @State private var target: Route?
    func body(content: Content) -> some View {
        content
            .onReceive(app.$pendingRoute) { r in if let r { target = r; app.pendingRoute = nil; app.tab = 0 } }
            .navigationDestination(isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } })) {
                if let t = target { RouteView(route: t) }
            }
    }
}

// MARK: - Search

struct MusicSearchView: View {
    @State private var q = ""
    @State private var shelves: [Shelf] = []
    @State private var loading = false
    @State private var recent = UserDefaults.standard.stringArray(forKey: "msearches") ?? []

    var body: some View {
        ScrollView {
            if shelves.isEmpty && !loading {
                VStack(alignment: .leading, spacing: 0) {
                    if !recent.isEmpty { Text("Recently Searched").font(.title3.bold()).padding() }
                    ForEach(recent, id: \.self) { s in
                        Button { q = s; run() } label: { HStack { Text(s).foregroundStyle(accent); Spacer() }.padding(.horizontal).padding(.vertical, 10) }
                        Divider().padding(.leading)
                    }
                }
            }
            if loading { LoadingView() }
            VStack(alignment: .leading, spacing: 24) { ForEach(shelves) { MusicShelfView(shelf: $0) } }.padding(.vertical)
        }
        .navigationTitle("Search")
        .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Artists, Songs, Albums and More")
        .onSubmit(of: .search) { run() }
    }

    func run() {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        recent = Array(([t] + recent.filter { $0 != t }).prefix(10))
        UserDefaults.standard.set(recent, forKey: "msearches")
        loading = true
        shelves = []
        Task { shelves = (try? await YT.shared.musicSearch(t)) ?? []; loading = false }
    }
}

// MARK: - Library

struct MusicLibraryView: View {
    let kind: String
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var app: AppState
    @State private var items: [Item] = []
    @State private var loading = true
    @State private var showNew = false
    @State private var newName = ""

    var title: String { ["playlists": "Playlists", "artists": "Artists", "albums": "Albums", "recent": "Recently Played"][kind] ?? "Library" }

    var body: some View {
        ScrollView {
            if kind == "recent" {
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, s in SongRow(song: s) { player.playSongs(items, at: i) }.padding(.horizontal) }
                }
            } else {
                if kind == "playlists" {
                    Button { showNew = true } label: {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)).frame(width: 56, height: 56).overlay(Image(systemName: "plus").font(.title2).foregroundStyle(accent))
                            Text("New Playlist…").font(.headline).foregroundStyle(accent)
                            Spacer()
                        }.padding(.horizontal)
                    }.buttonStyle(.plain)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 16)], spacing: 22) {
                    ForEach(items) { it in
                        NavigationLink(value: it.kind == .artist ? Route.artist(it.id) : it.kind == .album ? Route.album(it.id) : Route.musicPlaylist(it.id)) { ArtTile(item: it, size: 165) }.buttonStyle(.plain)
                    }
                }.padding()
            }
            if loading { LoadingView() } else if items.isEmpty { Text("Nothing here yet.").foregroundStyle(.secondary).padding(40) }
        }
        .navigationTitle(title)
        .task { await load() }
        .alert("New Playlist", isPresented: $showNew) {
            TextField("Playlist Title", text: $newName)
            Button("Create") {
                let n = newName
                newName = ""
                Task {
                    do { _ = try await YT.shared.createPlaylist(n); app.flash("Created “\(n)”"); await load() }
                    catch { app.flash(error.localizedDescription) }
                }
            }
            Button("Cancel", role: .cancel) { newName = "" }
        }
    }

    func load() async {
        if kind == "recent" { items = Library.recentlyPlayed; loading = false; return }
        loading = true
        if let lib = try? await YT.shared.musicLibrary() {
            switch kind {
            case "artists": items = lib.artists
            case "albums": items = lib.albums
            default:
                var seen = Set<String>()
                let mine = (try? await YT.shared.myPlaylists()) ?? []
                items = (mine + lib.playlists).filter { seen.insert($0.id).inserted }
            }
        }
        loading = false
    }
}

// MARK: - Album / playlist page

struct MusicCollectionView: View {
    enum Source: Hashable { case playlist(String), album(String) }
    let source: Source
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var page: ListPage?
    @State private var error: String?
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmDelete = false

    var playlistId: String? { if case .playlist(let id) = source { return id }; return nil }
    var isAlbum: Bool { if case .album = source { return true }; return false }

    var body: some View {
        ScrollView {
            if let p = page {
                VStack(spacing: 14) {
                    AsyncImage(url: URL(string: bigArt(p.thumb.isEmpty ? (p.items.first?.thumb ?? "") : p.thumb))) { $0.resizable().scaledToFill() } placeholder: {
                        ZStack { LinearGradient(colors: [accent.opacity(0.7), .gray.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing); Image(systemName: "music.note.list").font(.system(size: 60)) }
                    }
                    .frame(width: 250, height: 250).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
                    .padding(.top, 8)
                    VStack(spacing: 4) {
                        Text(p.title).font(.title2.bold()).multilineTextAlignment(.center)
                        let parts = p.subtitle.components(separatedBy: " • ")
                        Text(parts.first ?? "").font(.title3).foregroundStyle(accent)
                        Text((parts.dropFirst() + ["\(p.items.count) songs"]).joined(separator: " • ")).font(.caption).foregroundStyle(.secondary)
                    }.padding(.horizontal)
                    HStack(spacing: 14) {
                        Button { player.playSongs(p.items, radio: false) } label: { Label("Play", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6) }
                            .buttonStyle(.borderedProminent).tint(accent)
                        Button { player.playSongs(p.items, at: Int.random(in: 0..<max(1, p.items.count)), shuffle: true, radio: false) } label: {
                            Label("Shuffle", systemImage: "shuffle").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                        }.buttonStyle(.bordered).tint(accent)
                    }.padding(.horizontal).disabled(p.items.isEmpty)
                    LazyVStack(spacing: 0) {
                        ForEach(Array(p.items.enumerated()), id: \.element.id) { i, s in
                            SongRow(song: s, number: isAlbum ? i + 1 : nil, ownedPlaylist: p.owned ? playlistId : nil,
                                    onRemoved: { page?.items.removeAll { $0.id == s.id } }) { player.playSongs(p.items, at: i, radio: false) }
                                .padding(.horizontal)
                                .onAppear { if s.id == p.items.last?.id { more() } }
                            Divider().padding(.leading, isAlbum ? 54 : 76)
                        }
                    }
                    if p.items.isEmpty { Text(p.owned ? "This playlist is empty. Add songs with ••• on any song." : "No songs.").foregroundStyle(.secondary).padding(30) }
                }.padding(.bottom, 20)
            } else if let e = error { ErrorView(message: e) { Task { await load() } } }
            else { LoadingView() }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if page?.owned == true {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { newName = page?.title ?? ""; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete Playlist", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
        }
        .alert("Rename Playlist", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") {
                guard let id = playlistId else { return }
                let n = newName
                Task { do { try await YT.shared.renamePlaylist(id, n); page?.title = n; app.flash("Renamed") } catch { app.flash(error.localizedDescription) } }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this playlist from your YouTube account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Playlist", role: .destructive) {
                guard let id = playlistId else { return }
                Task { do { try await YT.shared.deletePlaylist(id); app.flash("Playlist deleted"); dismiss() } catch { app.flash(error.localizedDescription) } }
            }
        }
        .task { if page == nil { await load() } }
    }

    func load() async {
        do {
            switch source {
            case .playlist(let id):
                var p = try await YT.shared.musicPlaylist(id)
                if !p.owned, let mine = try? await YT.shared.myPlaylists() { p.owned = mine.contains { $0.id == id } }
                page = p
            case .album(let id): page = try await YT.shared.album(id)
            }
        } catch { self.error = error.localizedDescription }
    }

    func more() {
        guard let t = page?.continuation else { return }
        page?.continuation = nil
        Task { if let more = try? await YT.shared.musicMore(t) { page?.items += more } }
    }
}

// MARK: - Artist

struct ArtistView: View {
    let id: String
    @EnvironmentObject var player: PlayerManager
    @State private var title = ""
    @State private var subtitle = ""
    @State private var art = ""
    @State private var shelves: [Shelf] = []
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ZStack(alignment: .bottomLeading) {
                    AsyncImage(url: URL(string: art)) { $0.resizable().scaledToFill() } placeholder: { Color.white.opacity(0.05) }
                        .frame(height: 320).frame(maxWidth: .infinity).clipped()
                    LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(title).font(.system(size: 38, weight: .bold))
                        if !subtitle.isEmpty { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
                        HStack {
                            Button { if !songs.isEmpty { player.playSongs(songs) } } label: { Label("Play", systemImage: "play.fill").bold() }
                                .buttonStyle(.borderedProminent).tint(accent)
                            Button { if let s = songs.randomElement() { player.playSongs([s], radio: true) } } label: { Label("Station", systemImage: "dot.radiowaves.left.and.right").bold() }
                                .buttonStyle(.bordered).tint(.white)
                        }
                    }.padding()
                }
                if !loaded { LoadingView() }
                ForEach(shelves) { MusicShelfView(shelf: $0) }
            }
        }
        .ignoresSafeArea(edges: .top)
        .task {
            guard !loaded, let a = try? await YT.shared.artist(id) else { loaded = true; return }
            title = a.title; subtitle = a.subtitle; art = a.thumb; shelves = a.sections; loaded = true
        }
    }

    var songs: [Item] { shelves.flatMap(\.items).filter { $0.kind == .song } }
}

// MARK: - Mini player (above the tab bar)

struct MiniPlayerBar: View {
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var app: AppState

    var body: some View {
        if let c = player.current, app.watching == nil {
            VStack(spacing: 0) {
                GeometryReader { g in
                    Rectangle().fill(accent).frame(width: player.duration > 0 ? g.size.width * min(1, player.time / player.duration) : 0)
                }.frame(height: 2)
                HStack(spacing: 12) {
                    AsyncImage(url: c.thumbURL) { $0.resizable().scaledToFill() } placeholder: { Color.white.opacity(0.1) }
                        .frame(width: player.mode == .video ? 72 : 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(c.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if player.loading { ProgressView().frame(width: 36) }
                    else {
                        Button { player.toggle() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title3).frame(width: 36, height: 36) }
                    }
                    if player.mode == .music {
                        Button { player.next() } label: { Image(systemName: "forward.fill").font(.title3).frame(width: 36, height: 36) }
                    }
                    Button { player.close() } label: { Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 32, height: 36) }
                        .accessibilityLabel("Close player")
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
            .background(.ultraThinMaterial)
            .contentShape(Rectangle())
            .onTapGesture {
                if player.mode == .video { app.watching = c } else { app.showNowPlaying = true }
            }
        }
    }
}

// MARK: - Now Playing (Apple Music style)

struct NowPlayingView: View {
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var panel: Panel? = nil
    @State private var lyrics = ""
    @State private var lyricsFor = ""
    @State private var scrub: Double? = nil
    enum Panel { case queue, lyrics }

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                Capsule().fill(.white.opacity(0.4)).frame(width: 40, height: 5).padding(.top, 8)
                if let p = panel {
                    compactHeader.padding(.top, 14)
                    if p == .queue { queueList } else { lyricsView }
                } else {
                    Spacer(minLength: 10)
                    artwork
                    Spacer(minLength: 10)
                }
                controls
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 10)
        }
        .foregroundStyle(.white)
        .task(id: player.current?.id) { if panel == .lyrics { await loadLyrics() } }
    }

    var background: some View {
        ZStack {
            Color.black
            if let img = player.artwork {
                Image(uiImage: img).resizable().scaledToFill().blur(radius: 60).saturation(1.6).opacity(0.75).scaleEffect(1.4)
            }
            Color.black.opacity(0.28)
        }.ignoresSafeArea()
    }

    var artwork: some View {
        Group {
            if let img = player.artwork { Image(uiImage: img).resizable().scaledToFit() }
            else { RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.1)).aspectRatio(1, contentMode: .fit).overlay(ProgressView()) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 16)
        .scaleEffect(player.isPlaying ? 1 : 0.86)
        .animation(.spring(response: 0.45, dampingFraction: 0.62), value: player.isPlaying)
    }

    var compactHeader: some View {
        HStack(spacing: 12) {
            if let img = player.artwork { Image(uiImage: img).resizable().scaledToFill().frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 6)) }
            VStack(alignment: .leading) {
                Text(player.current?.title ?? "").font(.headline).lineLimit(1)
                Text(player.current?.artist ?? "").font(.subheadline).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            Spacer()
        }
    }

    var queueList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Playing Next").font(.headline)
                    Spacer()
                    Button { player.toggleShuffle() } label: { Image(systemName: "shuffle").padding(8).background(player.shuffle ? Color.white.opacity(0.3) : .clear, in: RoundedRectangle(cornerRadius: 8)) }
                    Button { player.cycleRepeat() } label: { Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat").padding(8).background(player.repeatMode != .off ? Color.white.opacity(0.3) : .clear, in: RoundedRectangle(cornerRadius: 8)) }
                }.padding(.vertical, 10)
                if player.radio { Text("Autoplay is on: similar songs keep playing.").font(.caption).foregroundStyle(.white.opacity(0.6)).padding(.bottom, 6) }
                ForEach(Array(player.queue.enumerated()).filter { $0.offset > player.index }, id: \.offset) { i, s in
                    SongRow(song: s) { player.jump(to: i) }
                }
            }
        }
    }

    var lyricsView: some View {
        ScrollView {
            Text(lyrics.isEmpty ? (lyricsFor == player.current?.id ? "No lyrics for this song." : "Loading lyrics…") : lyrics)
                .font(.system(size: 26, weight: .bold)).lineSpacing(10).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 20)
        }
        .task { await loadLyrics() }
    }

    func loadLyrics() async {
        guard let id = player.current?.id, lyricsFor != id else { return }
        lyrics = ""
        let l = (try? await YT.shared.lyrics(id)) ?? ""
        if player.current?.id == id { lyrics = l; lyricsFor = id }
    }

    var controls: some View {
        VStack(spacing: 14) {
            if panel == nil {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.current?.title ?? "").font(.title3.bold()).lineLimit(1)
                        Text(player.current?.artist ?? "").font(.title3).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                    }
                    Spacer()
                    Button { like() } label: { Image(systemName: player.liked ? "heart.fill" : "heart").font(.title3).foregroundStyle(player.liked ? accent : .white.opacity(0.8)) }
                    if let c = player.current {
                        Menu { SongMenuItems(song: c) } label: { Image(systemName: "ellipsis.circle.fill").font(.title2).symbolRenderingMode(.hierarchical) }
                    }
                }
            }
            VStack(spacing: 4) {
                Slider(value: Binding(get: { scrub ?? player.time }, set: { scrub = $0 }), in: 0...max(1, player.duration)) { editing in
                    if !editing, let s = scrub { player.seek(s); scrub = nil }
                }
                .tint(.white)
                HStack {
                    Text(clock(scrub ?? player.time)); Spacer()
                    if player.loading { ProgressView().scaleEffect(0.7).tint(.white) }
                    Spacer(); Text("-" + clock(max(0, player.duration - (scrub ?? player.time))))
                }.font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.6))
            }
            HStack {
                Spacer()
                Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 34)) }
                Spacer()
                Button { player.toggle() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 50)) }.frame(width: 80)
                Spacer()
                Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 34)) }
                Spacer()
            }.padding(.vertical, 4)
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill").font(.caption).foregroundStyle(.white.opacity(0.6))
                VolumeSlider().frame(height: 34)
                Image(systemName: "speaker.wave.3.fill").font(.caption).foregroundStyle(.white.opacity(0.6))
            }
            HStack {
                Button { panel = panel == .lyrics ? nil : .lyrics } label: { Image(systemName: "quote.bubble").padding(8).background(panel == .lyrics ? Color.white.opacity(0.3) : .clear, in: RoundedRectangle(cornerRadius: 8)) }
                Spacer()
                AirPlayButton().frame(width: 34, height: 34)
                Spacer()
                Button { panel = panel == .queue ? nil : .queue } label: { Image(systemName: "list.bullet").padding(8).background(panel == .queue ? Color.white.opacity(0.3) : .clear, in: RoundedRectangle(cornerRadius: 8)) }
            }.font(.title3).foregroundStyle(.white.opacity(0.8))
        }
    }

    func like() {
        guard let c = player.current else { return }
        let want = !player.liked
        player.liked = want
        Task { do { try await YT.shared.rate(c.id, want ? "like" : "none"); app.flash(want ? "Added to Liked Songs" : "Removed from Liked Songs") } catch { player.liked = !want; app.flash(error.localizedDescription) } }
    }
}

// MARK: - Add to playlist

struct AddToPlaylistView: View {
    let item: Item
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var playlists: [Item] = []
    @State private var loading = true
    @State private var added = Set<String>()
    @State private var newName = ""
    @State private var showNew = false

    var body: some View {
        NavigationStack {
            List {
                Button { showNew = true } label: { Label("New Playlist…", systemImage: "plus") }
                if item.kind != .song {
                    row(Item(kind: .playlist, id: "WL", title: "Watch later"))
                }
                ForEach(playlists) { row($0) }
                if loading { ProgressView().frame(maxWidth: .infinity) }
            }
            .navigationTitle("Add to Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { playlists = (try? await YT.shared.myPlaylists()) ?? []; loading = false }
            .alert("New Playlist", isPresented: $showNew) {
                TextField("Playlist Title", text: $newName)
                Button("Create") {
                    let n = newName
                    Task {
                        do { _ = try await YT.shared.createPlaylist(n, videoIds: [item.id]); app.flash("Added to “\(n)”"); dismiss() }
                        catch { app.flash(error.localizedDescription) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
    }

    func row(_ p: Item) -> some View {
        Button {
            Task {
                do { try await YT.shared.addToPlaylist(p.id, item.id); added.insert(p.id); app.flash("Added to \(p.title)") }
                catch { app.flash(error.localizedDescription) }
            }
        } label: {
            HStack(spacing: 12) {
                AsyncImage(url: p.thumbURL) { $0.resizable().scaledToFill() } placeholder: { RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.1)).overlay(Image(systemName: "music.note.list")) }
                    .frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 6))
                Text(p.title).foregroundStyle(.primary)
                Spacer()
                if added.contains(p.id) { Image(systemName: "checkmark").foregroundStyle(accent) }
            }
        }
    }
}


/// LT Music's "You": your account (switch channel), your library and settings.
struct MusicYouView: View {
    @EnvironmentObject var auth: AuthStore
    @EnvironmentObject var app: AppState
    @State private var accounts: [Account] = []
    @State private var showSwitch = false

    var body: some View {
        List {
            if !auth.signedIn {
                SignInPrompt(text: "Sign in with Google to get your YouTube Music library, mixes and liked songs.")
                    .listRowBackground(Color.clear)
            } else {
                HStack(spacing: 16) {
                    Avatar(url: URL(string: auth.accountPhoto), size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(auth.accountName.isEmpty ? "You" : auth.accountName).font(.title3.bold())
                        if !auth.accountHandle.isEmpty { Text(auth.accountHandle).foregroundStyle(.secondary) }
                        if accounts.count > 1 { Button("Switch channel") { showSwitch = true }.font(.footnote.bold()) }
                    }
                }.listRowBackground(Color.clear)
                Section("Library") {
                    NavigationLink(value: Route.musicLibrary("playlists")) { Label("Playlists", systemImage: "music.note.list") }
                    NavigationLink(value: Route.musicLibrary("artists")) { Label("Artists", systemImage: "music.mic") }
                    NavigationLink(value: Route.musicLibrary("albums")) { Label("Albums", systemImage: "square.stack") }
                    NavigationLink(value: Route.musicPlaylist("LM")) { Label("Liked Songs", systemImage: "heart.fill") }
                    NavigationLink(value: Route.musicLibrary("recent")) { Label("Recently Played", systemImage: "clock") }
                }
            }
            Section { NavigationLink(value: Route.settings) { Label("Settings", systemImage: "gearshape") } }
        }
        .scrollContentBackground(.hidden)
        .background(NeonBackground())
        .navigationTitle("You")
        .task { await load() }
        .refreshable { await load() }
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
        accounts = (try? await YT.shared.accounts()) ?? []
    }
}
