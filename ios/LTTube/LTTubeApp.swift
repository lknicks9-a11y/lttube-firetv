import SwiftUI

@main
struct LTTubeApp: App {
    @StateObject private var app = AppState.shared
    @StateObject private var auth = AuthStore.shared
    @StateObject private var player = PlayerManager.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(auth)
                .environmentObject(player)
                .preferredColorScheme(.dark)
                .tint(accent)
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()
    @Published var watching: Item?
    @Published var watchQueue: [Item] = []
    @Published var showNowPlaying = false
    @Published var showSignIn = false
    @Published var addToPlaylist: Item?
    @Published var toast: String?
    @Published var tab = 0
    @Published var reloadToken = UUID()
    @Published var pendingRoute: Route?

    func watch(_ item: Item, queue: [Item] = []) {
        watchQueue = queue
        watching = item
    }

    func flash(_ s: String) {
        toast = s
        let mine = s
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { if self.toast == mine { self.toast = nil } }
    }

    /// Call after signing in/out or switching channel so every screen reloads.
    func reloadAll() { reloadToken = UUID() }
}

struct RootView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var auth: AuthStore
    @EnvironmentObject var player: PlayerManager

    var body: some View {
        TabView(selection: $app.tab) {
            if isMusicApp {
                tab(MusicHomeView(), "Listen Now", "play.circle.fill", 0)
                tab(MusicSearchView(), "Search", "magnifyingglass", 1)
                tab(MusicYouView(), "You", "person.crop.circle.fill", 2)
            } else {
                tab(HomeView(), "Home", "house.fill", 0)
                tab(SubscriptionsView(), "Subscriptions", "rectangle.stack.badge.play.fill", 1)
                tab(YouView(), "You", "person.crop.circle.fill", 2)
            }
        }
        .id(app.reloadToken)
        .fullScreenCover(item: $app.watching) { item in
            WatchView(item: item).environmentObject(app).environmentObject(auth).environmentObject(player)
        }
        .sheet(isPresented: $app.showNowPlaying) {
            NowPlayingView().environmentObject(app).environmentObject(auth).environmentObject(player)
        }
        .sheet(isPresented: $app.showSignIn) {
            SignInView {
                Task {
                    await auth.refreshAccount()
                    app.reloadAll()
                    if let list = try? await YT.shared.accounts(), list.count > 1 { app.flash("Pick your channel in You → Switch channel") }
                }
            }
        }
        .sheet(item: $app.addToPlaylist) { item in
            AddToPlaylistView(item: item).environmentObject(app)
        }
        .overlay(alignment: .top) {
            if let t = app.toast { Toast(text: t).padding(.top, 8).transition(.move(edge: .top).combined(with: .opacity)) }
        }
        .animation(.easeInOut(duration: 0.25), value: app.toast)
        .task { await auth.refreshAccount() }
        .onReceive(NotificationCenter.default.publisher(for: .sponsorSkipped)) { _ in app.flash("Skipped sponsor") }
    }

    private func tab<V: View>(_ v: V, _ title: String, _ icon: String, _ tag: Int) -> some View {
        NavigationStack {
            v.navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
        .safeAreaInset(edge: .bottom) { MiniPlayerBar() }
        .tabItem { Label(title, systemImage: icon) }
        .tag(tag)
    }
}

struct RouteView: View {
    let route: Route
    var body: some View {
        switch route {
        case .channel(let id): ChannelView(id: id)
        case .playlist(let id): PlaylistView(id: id)
        case .musicPlaylist(let id): MusicCollectionView(source: .playlist(id))
        case .album(let id): MusicCollectionView(source: .album(id))
        case .artist(let id): ArtistView(id: id)
        case .search(let q): SearchView(initial: q)
        case .musicSearch: MusicSearchView()
        case .musicLibrary(let kind): MusicLibraryView(kind: kind)
        case .settings: SettingsView()
        case .history: HistoryView()
        case .channels: ChannelsListView()
        }
    }
}
