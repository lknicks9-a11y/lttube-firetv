import SwiftUI
import AVKit
import MediaPlayer

#if MUSIC_APP
/// LT Music: its own app (YouTube Music only), pink like LT Music on Fire TV.
let isMusicApp = true
let accent = Color(red: 1, green: 79 / 255, blue: 123 / 255)
#else
/// LTTube: videos (YouTube) only — music is its own app, LT Music.
let isMusicApp = false
let accent = Color("AccentColor")
#endif
let neonBG = Color(red: 0.078, green: 0.020, blue: 0.165)

enum Route: Hashable {
    case channel(String)
    case playlist(String)
    case musicPlaylist(String)
    case album(String)
    case artist(String)
    case search(String)
    case musicSearch
    case musicLibrary(String)
    case settings
    case history
    case channels
}

/// Opens the right screen for any item.
struct ItemLink<Label: View>: View {
    let item: Item
    var queue: [Item] = []
    @ViewBuilder var label: () -> Label
    @EnvironmentObject var app: AppState

    var body: some View {
        switch item.kind {
        case .video, .short:
            Button { app.watch(item, queue: queue) } label: { label() }.buttonStyle(.plain)
        case .song:
            Button { PlayerManager.shared.playSongs(queue.isEmpty ? [item] : queue, at: max(0, queue.firstIndex(of: item) ?? 0)) } label: { label() }.buttonStyle(.plain)
        case .channel:
            NavigationLink(value: Route.channel(item.id)) { label() }.buttonStyle(.plain)
        case .playlist:
            NavigationLink(value: Route.playlist(item.id)) { label() }.buttonStyle(.plain)
        case .album:
            NavigationLink(value: Route.album(item.id)) { label() }.buttonStyle(.plain)
        case .artist:
            NavigationLink(value: Route.artist(item.id)) { label() }.buttonStyle(.plain)
        }
    }
}

struct Thumb: View {
    let url: URL?
    var ratio: CGFloat = 16 / 9
    var corner: CGFloat = 12
    var body: some View {
        Color.white.opacity(0.06)
            .aspectRatio(ratio, contentMode: .fit)
            .overlay {
                AsyncImage(url: url) { phase in
                    if let img = phase.image { img.resizable().scaledToFill() }
                    else if phase.error != nil, let u = url, u.absoluteString.contains("oardefault") {
                        AsyncImage(url: URL(string: u.absoluteString.replacingOccurrences(of: "oardefault", with: "hqdefault"))) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
                    } else { Color.clear }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

struct Badge: View {
    let text: String
    var body: some View {
        if !text.isEmpty {
            Text(text).font(.caption2.weight(.semibold)).padding(.horizontal, 5).padding(.vertical, 2)
                .background(text == "LIVE" ? Color.red : Color.black.opacity(0.8)).foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 4)).padding(6)
        }
    }
}

/// Big video card like the YouTube app's home feed.
struct VideoCard: View {
    let item: Item
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Thumb(url: item.thumbURL, corner: 14).overlay(alignment: .bottomTrailing) { Badge(text: item.duration) }
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(2).foregroundStyle(.primary)
                Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }.padding(.horizontal, 4)
        }
        .contentShape(Rectangle())
    }
}

/// Compact row (search results, related, playlists).
struct VideoRow: View {
    let item: Item
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Thumb(url: item.thumbURL, corner: 10).frame(width: 160).overlay(alignment: .bottomTrailing) { Badge(text: item.kind == .playlist ? "Playlist" : item.duration) }
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.subheadline.weight(.medium)).lineLimit(3)
                Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

struct ChannelRow: View {
    let item: Item
    var body: some View {
        HStack(spacing: 14) {
            Avatar(url: item.thumbURL, size: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.headline)
                Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
        }.contentShape(Rectangle())
    }
}

struct ShortCard: View {
    let item: Item
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Thumb(url: item.thumbURL, ratio: 9 / 16, corner: 12)
            Text(item.title).font(.caption.weight(.semibold)).lineLimit(2)
            Text(item.subtitle).font(.caption2).foregroundStyle(.secondary)
        }.frame(width: 150)
    }
}

struct Avatar: View {
    let url: URL?
    var size: CGFloat = 36
    var body: some View {
        AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Circle().fill(Color.white.opacity(0.1)) }
            .frame(width: size, height: size).clipShape(Circle())
    }
}

/// Any list of items, shown the way YouTube shows that kind.
struct ItemList: View {
    let items: [Item]
    var compact = false
    var onReachEnd: (() -> Void)? = nil

    var body: some View {
        let shorts = items.filter { $0.kind == .short }
        let rest = items.filter { $0.kind != .short }
        LazyVStack(alignment: .leading, spacing: compact ? 14 : 22) {
            if !shorts.isEmpty {
                Text("Shorts").font(.title3.bold()).padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) { ForEach(shorts) { s in ItemLink(item: s) { ShortCard(item: s) } } }.padding(.horizontal)
                }
            }
            ForEach(rest) { it in
                Group {
                    switch it.kind {
                    case .channel: ItemLink(item: it) { ChannelRow(item: it) }
                    default:
                        ItemLink(item: it, queue: rest.filter { $0.kind == .video }) {
                            if compact || it.kind == .playlist { VideoRow(item: it) } else { VideoCard(item: it) }
                        }
                    }
                }
                .padding(.horizontal, compact ? 16 : 12)
                .onAppear { if it.id == rest.last?.id { onReachEnd?() } }
            }
        }
    }
}

struct LoadingView: View {
    var body: some View { ProgressView().tint(accent).frame(maxWidth: .infinity, minHeight: 200) }
}

struct ErrorView: View {
    let message: String
    var retry: () -> Void
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(.secondary)
            Text(message).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Try again", action: retry).buttonStyle(.borderedProminent).tint(accent)
        }.padding(30).frame(maxWidth: .infinity)
    }
}

struct SignInPrompt: View {
    @EnvironmentObject var app: AppState
    var text = "Sign in with Google to see your own feed, subscriptions, playlists and music."
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle.badge.plus").font(.system(size: 44)).foregroundStyle(accent)
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button { app.showSignIn = true } label: { Text("Sign in with Google").bold().frame(maxWidth: 260) }
                .buttonStyle(.borderedProminent).tint(accent)
        }.padding(30).frame(maxWidth: .infinity)
    }
}

/// Native iOS video player (Picture in Picture, AirPlay, background audio).
struct VideoPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.allowsPictureInPicturePlayback = true
        vc.canStartPictureInPictureAutomaticallyFromInline = true
        vc.videoGravity = .resizeAspect
        return vc
    }
    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {
        if vc.player !== player { vc.player = player }
    }
}

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = UIColor.white.withAlphaComponent(0.7)
        v.activeTintColor = UIColor(red: 1, green: 0.31, blue: 0.85, alpha: 1)
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(frame: .zero)
        v.tintColor = .white
        return v
    }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

struct Toast: View {
    let text: String
    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule()).shadow(radius: 10)
    }
}

/// Neon-night background used behind the main screens.
struct NeonBackground: View {
    var body: some View {
        ZStack {
            neonBG
            LinearGradient(colors: [Color(red: 0.45, green: 0.08, blue: 0.48).opacity(0.55), .clear], startPoint: .bottom, endPoint: .center)
            RadialGradient(colors: [Color(red: 1, green: 0.45, blue: 0.6).opacity(0.25), .clear], center: .init(x: 0.5, y: 1.05), startRadius: 10, endRadius: 420)
        }.ignoresSafeArea()
    }
}
