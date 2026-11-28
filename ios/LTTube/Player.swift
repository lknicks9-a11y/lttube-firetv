import Foundation
import AVFoundation
import MediaPlayer
import Combine
import UIKit

/// One player for the whole app (like the YouTube app): videos and songs share it,
/// so audio keeps going when you leave a video, lock the phone or switch apps.
@MainActor
final class PlayerManager: ObservableObject {
    static let shared = PlayerManager()

    enum Mode { case video, music }
    enum Repeat: String { case off, all, one }

    let player = AVPlayer()
    @Published var mode: Mode = .video
    @Published var queue: [Item] = []
    @Published var index: Int = 0
    @Published var current: Item?
    @Published var isPlaying = false
    @Published var loading = false
    @Published var time: Double = 0
    @Published var duration: Double = 0
    @Published var error: String?
    @Published var shuffle = false
    @Published var repeatMode: Repeat = Repeat(rawValue: UserDefaults.standard.string(forKey: "repeat") ?? "off") ?? .off
    @Published var radio = true
    @Published var liked = false
    @Published var artwork: UIImage?

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObs: NSKeyValueObservation?
    private var rateObs: NSKeyValueObservation?
    private var skipSegments: [(Double, Double)] = []
    private var loadTask: Task<Void, Never>?
    private var extending = false

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        player.allowsExternalPlayback = true
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            Task { @MainActor in self?.tick(t.seconds) }
        }
        rateObs = player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
            Task { @MainActor in
                self?.isPlaying = p.timeControlStatus == .playing
                self?.loading = p.timeControlStatus == .waitingToPlayAtSpecifiedRate
                self?.updateNowPlaying()
            }
        }
        setupRemote()
    }

    // MARK: starting playback

    func playVideo(_ item: Item, startAt: Double? = nil) {
        mode = .video
        radio = false
        queue = [item]
        index = 0
        load(item, startAt: startAt ?? resumePoint(item.id))
    }

    func playSongs(_ list: [Item], at i: Int = 0, shuffle sh: Bool = false, radio r: Bool = true) {
        let songs = list.filter { $0.isPlayable }
        guard !songs.isEmpty else { return }
        mode = .music
        radio = r
        var q = songs
        var start = max(0, min(i, q.count - 1))
        if sh {
            let first = q.remove(at: start)
            q.shuffle()
            q.insert(first, at: 0)
            start = 0
        }
        shuffle = sh
        queue = q
        index = start
        load(q[start])
    }

    func playNext(_ item: Item) {
        guard current != nil else { playSongs([item]); return }
        queue.insert(item, at: min(index + 1, queue.count))
    }

    func addToQueue(_ item: Item) {
        guard current != nil else { playSongs([item]); return }
        queue.append(item)
    }

    func jump(to i: Int) {
        guard queue.indices.contains(i) else { return }
        index = i
        load(queue[i])
    }

    private func load(_ item: Item, startAt: Double = 0) {
        loadTask?.cancel()
        savePosition()
        current = item
        error = nil
        loading = true
        liked = false
        time = 0
        duration = 0
        artwork = nil
        skipSegments = []
        player.pause()
        player.replaceCurrentItem(with: nil)
        updateNowPlaying()
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let s = try await YT.shared.stream(item.id)
                if Task.isCancelled { return }
                let asset = AVURLAsset(url: s.url, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": YT.safariUA]])
                let pi = AVPlayerItem(asset: asset)
                pi.preferredForwardBufferDuration = 30
                self.observe(pi)
                self.player.replaceCurrentItem(with: pi)
                if startAt > 5 { await self.player.seek(to: CMTime(seconds: startAt, preferredTimescale: 600)) }
                self.player.play()
                if self.duration == 0 { self.duration = s.length }
                if var c = self.current, c.id == item.id {
                    if c.title.isEmpty { c.title = s.title }
                    if c.channel.isEmpty { c.channel = s.author }
                    if c.thumb.isEmpty { c.thumb = s.thumb }
                    self.current = c
                }
                self.loadArtwork()
                self.updateNowPlaying()
                self.loadSponsorBlock(item.id)
                await self.pickOriginalAudio(pi)
                if self.mode == .music { self.extendIfNeeded() }
                self.remember(item)
            } catch {
                if Task.isCancelled { return }
                self.loading = false
                self.error = error.localizedDescription
                if self.mode == .music, self.index + 1 < self.queue.count {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.next() }
                }
            }
        }
    }

    private func observe(_ pi: AVPlayerItem) {
        if let e = endObserver { NotificationCenter.default.removeObserver(e) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: pi, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.ended() }
        }
        statusObs = pi.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                if item.status == .readyToPlay {
                    let d = item.duration.seconds
                    if d.isFinite && d > 0 { self.duration = d }
                    self.loading = false
                } else if item.status == .failed {
                    self.loading = false
                    self.error = item.error?.localizedDescription ?? "Playback failed"
                }
            }
        }
    }

    /// YouTube auto-dubs many videos. Prefer the original-language audio track.
    private func pickOriginalAudio(_ pi: AVPlayerItem) async {
        guard let group = try? await pi.asset.loadMediaSelectionGroup(for: .audible) else { return }
        let opts = group.options
        guard opts.count > 1 else { return }
        let pick = opts.first { $0.displayName.localizedCaseInsensitiveContains("original") }
            ?? opts.first { ($0.extendedLanguageTag ?? "").hasPrefix(Locale.current.language.languageCode?.identifier ?? "en") }
        if let pick { pi.select(pick, in: group) }
    }

    private func ended() {
        clearPosition()
        if mode == .music {
            if repeatMode == .one { player.seek(to: .zero); player.play(); return }
            next()
        } else {
            isPlaying = false
            NotificationCenter.default.post(name: .videoEnded, object: current)
        }
    }

    // MARK: transport

    func toggle() { isPlaying ? player.pause() : player.play() }
    func play() { player.play() }
    func pause() { player.pause() }

    func next() {
        if index + 1 < queue.count { index += 1; load(queue[index]); return }
        if repeatMode == .all, !queue.isEmpty { index = 0; load(queue[0]); return }
        if radio, mode == .music {
            Task {
                await extend()
                if index + 1 < queue.count { index += 1; load(queue[index]) }
            }
        }
    }

    func previous() {
        if time > 3 || index == 0 { seek(0); return }
        index -= 1
        load(queue[index])
    }

    func seek(_ t: Double) {
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600))
        time = t
        updateNowPlaying()
    }

    func skip(_ by: Double) { seek(max(0, min(duration, time + by))) }

    func cycleRepeat() {
        repeatMode = repeatMode == .off ? .all : repeatMode == .all ? .one : .off
        UserDefaults.standard.set(repeatMode.rawValue, forKey: "repeat")
    }

    func toggleShuffle() {
        shuffle.toggle()
        if shuffle, index + 1 < queue.count {
            var rest = Array(queue[(index + 1)...])
            rest.shuffle()
            queue = Array(queue[...index]) + rest
        }
    }

    func close() {
        savePosition()
        loadTask?.cancel()
        player.pause()
        player.replaceCurrentItem(with: nil)
        current = nil
        queue = []
        index = 0
        isPlaying = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: music radio

    private func extendIfNeeded() {
        if radio, index >= queue.count - 2 { Task { await extend() } }
    }

    private func extend() async {
        guard !extending, let seed = queue.last ?? current else { return }
        extending = true
        defer { extending = false }
        guard let more = try? await YT.shared.upNext(seed.id) else { return }
        let have = Set(queue.map(\.id))
        queue += more.filter { !have.contains($0.id) }
    }

    // MARK: time, SponsorBlock, resume

    private func tick(_ t: Double) {
        guard t.isFinite else { return }
        time = t
        for (s, e) in skipSegments where t >= s && t < e - 0.5 {
            seek(e)
            NotificationCenter.default.post(name: .sponsorSkipped, object: nil)
            break
        }
        if Int(t) % 5 == 0 { savePosition() }
    }

    private func loadSponsorBlock(_ id: String) {
        guard UserDefaults.standard.object(forKey: "sponsorblock") as? Bool ?? true else { return }
        let cats = ["sponsor", "selfpromo", "interaction", "music_offtopic"]
        let catJSON = "[" + cats.map { "\"\($0)\"" }.joined(separator: ",") + "]"
        guard let u = URL(string: "https://sponsor.ajay.app/api/skipSegments?videoID=\(id)&categories=\(catJSON.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") else { return }
        Task {
            guard let (data, resp) = try? await URLSession.shared.data(from: u), (resp as? HTTPURLResponse)?.statusCode == 200,
                  let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return }
            let segs = arr.compactMap { d -> (Double, Double)? in
                guard (d["actionType"] as? String ?? "skip") == "skip", let s = d["segment"] as? [Double], s.count == 2 else { return nil }
                return (s[0], s[1])
            }
            if self.current?.id == id { self.skipSegments = segs }
        }
    }

    private func resumePoint(_ id: String) -> Double {
        let t = UserDefaults.standard.double(forKey: "pos." + id)
        return t > 20 ? t : 0
    }

    private func savePosition() {
        guard let c = current, mode == .video, time > 20, duration > 0, time < duration - 20 else { return }
        UserDefaults.standard.set(time, forKey: "pos." + c.id)
        var cw = Library.continueWatching
        cw.removeAll { $0.item.id == c.id }
        cw.insert(.init(item: c, position: time, duration: duration), at: 0)
        Library.continueWatching = Array(cw.prefix(20))
    }

    private func clearPosition() {
        guard let c = current else { return }
        UserDefaults.standard.removeObject(forKey: "pos." + c.id)
        Library.continueWatching.removeAll { $0.item.id == c.id }
    }

    private func remember(_ item: Item) {
        guard mode == .music else { return }
        var r = Library.recentlyPlayed
        r.removeAll { $0.id == item.id }
        r.insert(item, at: 0)
        Library.recentlyPlayed = Array(r.prefix(40))
    }

    // MARK: lock screen / Control Center

    private func loadArtwork() {
        guard let c = current, let u = c.thumbURL else { return }
        let big = URL(string: bigArt(u.absoluteString, size: 600)) ?? u
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: big), let img = UIImage(data: data) else { return }
            if self.current?.id == c.id { self.artwork = img; self.updateNowPlaying() }
        }
    }

    func updateNowPlaying() {
        guard let c = current else { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: c.title,
            MPMediaItemPropertyArtist: c.artist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let img = artwork { info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img } }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func setupRemote() {
        let rc = MPRemoteCommandCenter.shared()
        rc.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.play() }; return .success }
        rc.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        rc.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        rc.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }
        rc.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.previous() }; return .success }
        rc.changePlaybackPositionCommand.addTarget { [weak self] e in
            if let e = e as? MPChangePlaybackPositionCommandEvent { Task { @MainActor in self?.seek(e.positionTime) } }
            return .success
        }
    }
}

extension Notification.Name {
    static let videoEnded = Notification.Name("lttube.videoEnded")
    static let sponsorSkipped = Notification.Name("lttube.sponsorSkipped")
}

/// Things remembered on the phone.
enum Library {
    struct Progress: Codable { var item: Item; var position: Double; var duration: Double }

    static var continueWatching: [Progress] {
        get { load("cw") ?? [] }
        set { save("cw", newValue) }
    }
    static var recentlyPlayed: [Item] {
        get { load("recent") ?? [] }
        set { save("recent", newValue) }
    }
    static var recentSearches: [String] {
        get { UserDefaults.standard.stringArray(forKey: "searches") ?? [] }
        set { UserDefaults.standard.set(Array(newValue.prefix(12)), forKey: "searches") }
    }

    private static func load<T: Decodable>(_ k: String) -> T? {
        guard let d = UserDefaults.standard.data(forKey: k) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }
    private static func save<T: Encodable>(_ k: String, _ v: T) {
        if let d = try? JSONEncoder().encode(v) { UserDefaults.standard.set(d, forKey: k) }
    }
}
