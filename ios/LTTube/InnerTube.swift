import Foundation

struct YTError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Minimal YouTube "InnerTube" client (the private API youtube.com and the YouTube apps use).
final class YT {
    static let shared = YT()

    static let safariUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
    static let iosUA = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"

    private var webVersion = "2.20251030.01.00"
    private var musicVersion = "1.20251027.01.00"
    private var visitorData = ""
    private var configLoaded = false
    private let session: URLSession
    private let anonSession: URLSession

    var pageId: String? {
        get { UserDefaults.standard.string(forKey: "pageId") }
        set { UserDefaults.standard.set(newValue, forKey: "pageId") }
    }

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.httpCookieAcceptPolicy = .always
        cfg.timeoutIntervalForRequest = 25
        session = URLSession(configuration: cfg)
        let anon = URLSessionConfiguration.ephemeral
        anon.httpShouldSetCookies = false
        anon.timeoutIntervalForRequest = 25
        anonSession = URLSession(configuration: anon)
    }

    // MARK: config

    /// Read the current client versions from the real pages so requests look current.
    func loadConfig() async {
        if configLoaded { return }
        configLoaded = true
        async let web = fetchPage("https://www.youtube.com/?hl=en")
        async let music = fetchPage("https://music.youtube.com/?hl=en")
        let (w, m) = await (web, music)
        if let v = match(w, #""INNERTUBE_CLIENT_VERSION":"([^"]+)""#) { webVersion = v }
        if let v = match(w, #""VISITOR_DATA":"([^"]+)""#) { visitorData = v }
        if let v = match(m, #""INNERTUBE_CLIENT_VERSION":"([^"]+)""#) { musicVersion = v }
    }

    private func fetchPage(_ s: String) async -> String {
        var req = URLRequest(url: URL(string: s)!)
        req.setValue(Self.safariUA, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await session.data(for: req) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    private func match(_ s: String, _ pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern), let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }

    // MARK: requests

    enum Client { case web, music }

    func call(_ endpoint: String, _ body: J = [:], client: Client = .web) async throws -> J {
        await loadConfig()
        let host = client == .music ? "https://music.youtube.com" : "https://www.youtube.com"
        var req = URLRequest(url: URL(string: "\(host)/youtubei/v1/\(endpoint)?prettyPrint=false")!)
        req.httpMethod = "POST"
        var ctx: J = ["client": ["clientName": client == .music ? "WEB_REMIX" : "WEB",
                                  "clientVersion": client == .music ? musicVersion : webVersion,
                                  "hl": "en", "gl": "US", "platform": "DESKTOP", "visitorData": visitorData] as J]
        var user: J = ["lockedSafetyMode": false]
        if let p = pageId, AuthStore.shared.signedIn { user["onBehalfOfUser"] = p }
        ctx["user"] = user
        var full = body
        full["context"] = ctx
        req.httpBody = try JSONSerialization.data(withJSONObject: full)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.safariUA, forHTTPHeaderField: "User-Agent")
        req.setValue(host, forHTTPHeaderField: "Origin")
        req.setValue(host, forHTTPHeaderField: "X-Origin")
        req.setValue(host + "/", forHTTPHeaderField: "Referer")
        req.setValue(client == .music ? "67" : "1", forHTTPHeaderField: "X-Youtube-Client-Name")
        req.setValue(client == .music ? musicVersion : webVersion, forHTTPHeaderField: "X-Youtube-Client-Version")
        if !visitorData.isEmpty { req.setValue(visitorData, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        if let auth = AuthStore.shared.authHeader(origin: host) {
            req.setValue(auth, forHTTPHeaderField: "Authorization")
            req.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")
        }
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? J else { throw YTError(message: "YouTube sent an unreadable answer (\(code)).") }
        if code >= 400 {
            let msg = (json.at("error.message") as? String) ?? "Request failed (\(code))"
            throw YTError(message: msg)
        }
        return json
    }

    func browse(_ browseId: String, params: String? = nil, client: Client = .web) async throws -> J {
        var b: J = ["browseId": browseId]
        if let params { b["params"] = params }
        return try await call("browse", b, client: client)
    }

    func more(_ token: String, client: Client = .web) async throws -> J {
        try await call("browse", ["continuation": token], client: client)
    }

    /// Token for the next page: the last "continuation item" in the response.
    static func nextToken(_ root: J) -> String? {
        let all = deepAll(root, "continuationItemRenderer")
        if let last = all.last, let t = deepFind(last["continuationItemRenderer"], "token") as? String { return t }
        if let d = deepFind(root, "nextContinuationData") as? J { return d.str("continuation") }
        return nil
    }

    func feed(_ browseId: String, params: String? = nil) async throws -> Feed {
        let r = try await browse(browseId, params: params)
        return Feed(items: Parser.items(r["contents"]), sections: Parser.sections(r["contents"]), continuation: Self.nextToken(r))
    }

    func feedMore(_ token: String) async throws -> Feed {
        let r = try await more(token)
        return Feed(items: Parser.items(r["onResponseReceivedActions"] ?? r["continuationContents"] ?? r), continuation: Self.nextToken(r))
    }

    // MARK: YouTube

    func home() async throws -> Feed { try await feed("FEwhat_to_watch") }
    func subscriptions() async throws -> Feed { try await feed("FEsubscriptions") }
    func history() async throws -> Feed { try await feed("FEhistory") }

    func subscribedChannels() async throws -> [Item] {
        let r = try await browse("FEchannels")
        return Parser.items(r["contents"]).filter { $0.kind == .channel }
    }

    func myPlaylists() async throws -> [Item] {
        for id in ["FEplaylist_aggregation", "FElibrary"] {
            if let r = try? await browse(id) {
                let list = Parser.playlists(r["contents"])
                if !list.isEmpty { return list }
            }
        }
        return []
    }

    func playlist(_ id: String) async throws -> ListPage {
        let r = try await browse("VL" + id)
        let header = r["header"]
        var title = text(deepFind(header, "title"))
        if title.isEmpty { title = id == "LL" ? "Liked videos" : id == "WL" ? "Watch later" : "Playlist" }
        let items = Parser.items(r["contents"]).filter { $0.kind == .video || $0.kind == .short }
        let owner = text(deepFind(header, "ownerText"))
        return ListPage(title: title, subtitle: owner, thumb: thumb(header), items: items, continuation: Self.nextToken(r))
    }

    func search(_ q: String, filter: String? = nil) async throws -> Feed {
        let params: [String: String] = ["video": "EgIQAQ%3D%3D", "channel": "EgIQAg%3D%3D", "playlist": "EgIQAw%3D%3D", "shorts": "EgIQCQ%3D%3D"]
        var b: J = ["query": q]
        if let f = filter, let p = params[f] { b["params"] = p.removingPercentEncoding ?? p }
        let r = try await call("search", b)
        return Feed(items: Parser.items(r["contents"]), continuation: Self.nextToken(r))
    }

    func searchMore(_ token: String) async throws -> Feed {
        let r = try await call("search", ["continuation": token])
        return Feed(items: Parser.items(r["onResponseReceivedCommands"] ?? r), continuation: Self.nextToken(r))
    }

    func suggestions(_ q: String) async -> [String] {
        guard let u = URL(string: "https://suggestqueries-clients6.youtube.com/complete/search?client=youtube&ds=yt&hl=en&q=\(q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q)") else { return [] }
        guard let (data, _) = try? await anonSession.data(from: u) else { return [] }
        let s = String(decoding: data, as: UTF8.self)
        guard let start = s.firstIndex(of: "["), let end = s.lastIndex(of: "]") else { return [] }
        let json = (try? JSONSerialization.jsonObject(with: Data(s[start...end].utf8))) as? [Any]
        return ((json?.count ?? 0) > 1 ? (json?[1] as? [Any]) ?? [] : []).compactMap { ($0 as? [Any])?.first as? String }
    }

    func next(_ videoId: String) async throws -> VideoDetails {
        let r = try await call("next", ["videoId": videoId, "contentCheckOk": true, "racyCheckOk": true])
        var d = VideoDetails(id: videoId)
        let contents = r.at("contents.twoColumnWatchNextResults.results.results.contents")
        if let primary = (deepFind(contents, "videoPrimaryInfoRenderer") as? J) {
            d.title = text(primary["title"])
            let shortViews = text(deepFind(primary["viewCount"], "shortViewCount"))
            d.views = shortViews.isEmpty ? text(deepFind(primary["viewCount"], "viewCount")) : shortViews
            d.published = text(primary["relativeDateText"]).isEmpty ? text(primary["dateText"]) : text(primary["relativeDateText"])
            if let likeVM = deepFind(primary, "likeButtonViewModel") {
                d.likes = (deepFind(likeVM, "title") as? String) ?? ""
            }
        }
        if let sec = (deepFind(contents, "videoSecondaryInfoRenderer") as? J) {
            let owner = deepFind(sec, "videoOwnerRenderer") as? J
            d.channel = text(owner?["title"])
            d.channelId = Parser.channelBrowseId(owner)
            d.channelThumb = thumb(owner?["thumbnail"], target: 88)
            d.subscribers = text(owner?["subscriberCountText"])
            d.description = text(sec["attributedDescription"])
            if d.description.isEmpty { d.description = text(sec["description"]) }
            if let s = deepFind(sec, "subscribed") as? Bool { d.subscribed = s }
        }
        if let ls = deepFind(r["frameworkUpdates"], "likeStatus") as? String { d.liked = ls == "LIKE"; d.disliked = ls == "DISLIKE" }
        if let subs = deepAll(r["frameworkUpdates"], "subscriptionStateEntity").first?.obj("subscriptionStateEntity")?["subscribed"] as? Bool { d.subscribed = d.subscribed || subs }
        d.related = Parser.items(r.at("contents.twoColumnWatchNextResults.secondaryResults")).filter { $0.kind == .video }
        for sec in deepAll(contents, "itemSectionRenderer") {
            if "\(sec)".contains("comment-item-section"), let t = deepFind(sec, "token") as? String { d.commentsToken = t; break }
        }
        if d.commentsToken == nil { d.commentsToken = deepAll(contents, "continuationItemRenderer").compactMap { deepFind($0, "token") as? String }.last }
        return d
    }

    func comments(_ token: String) async throws -> ([Comment], String?) {
        let r = try await call("next", ["continuation": token])
        var out: [Comment] = []
        // New comment format: data lives in "commentEntityPayload" mutations.
        for e in deepAll(r["frameworkUpdates"], "commentEntityPayload") {
            let p = e.obj("commentEntityPayload") ?? [:]
            let props = p.obj("properties") ?? [:]
            let author = p.obj("author") ?? [:]
            out.append(Comment(author: author.str("displayName") ?? "", avatar: author.str("avatarThumbnailUrl") ?? "",
                               text: text(props["content"]), likes: (p.at("toolbar.likeCountNotliked") as? String) ?? "",
                               published: props.str("publishedTime") ?? ""))
        }
        if out.isEmpty {
            for c in deepAll(r, "commentRenderer") {
                let cr = c.obj("commentRenderer") ?? [:]
                out.append(Comment(author: text(cr["authorText"]), avatar: thumb(cr["authorThumbnail"], target: 88), text: text(cr["contentText"]), likes: text(cr["voteCount"]), published: text(cr["publishedTimeText"])))
            }
        }
        let nextTok = deepAll(r["onResponseReceivedEndpoints"], "continuationItemRenderer").compactMap { deepFind($0, "token") as? String }.last
        return (out.filter { !$0.text.isEmpty }, nextTok)
    }

    func channel(_ id: String) async throws -> (ChannelPage, Feed) {
        let r = try await browse(id)
        var c = ChannelPage(id: id)
        let header = r["header"]
        c.title = text(deepFind(header, "title"))
        if c.title.isEmpty { c.title = text(r.at("metadata.channelMetadataRenderer.title")) }
        c.avatar = thumb(r.at("metadata.channelMetadataRenderer.avatar") ?? deepFind(header, "avatar"), target: 176)
        c.banner = thumb(deepFind(header, "banner"), target: 1280)
        c.description = text(r.at("metadata.channelMetadataRenderer.description"))
        let rows = deepAll(header, "metadataParts").flatMap { ($0["metadataParts"] as? [Any] ?? []).map { text(($0 as? J)?["text"]) } }.filter { !$0.isEmpty }
        c.handle = rows.first { $0.hasPrefix("@") } ?? ""
        c.stats = rows.filter { !$0.hasPrefix("@") }.joined(separator: " • ")
        if let s = deepFind(r["frameworkUpdates"], "subscribed") as? Bool { c.subscribed = s } else if let s = deepFind(header, "subscribed") as? Bool { c.subscribed = s }
        for t in deepAll(r["contents"], "tabRenderer") {
            let tr = t.obj("tabRenderer") ?? [:]
            let name = tr.str("title") ?? ""
            let params = (tr.at("endpoint.browseEndpoint.params") as? String) ?? ""
            if !name.isEmpty, !params.isEmpty, !c.tabs.contains(where: { $0.name == name }) { c.tabs.append(ChannelTab(name: name, params: params)) }
        }
        let feed = Feed(items: Parser.items(r["contents"]), sections: Parser.sections(r["contents"]), continuation: Self.nextToken(r))
        return (c, feed)
    }

    func channelTab(_ id: String, params: String) async throws -> Feed { try await feed(id, params: params) }

    func accountInfo() async throws -> Account {
        let r = try await call("account/account_menu", [:])
        let name = text(deepFind(r, "accountName"))
        let handle = text(deepFind(r, "channelHandle"))
        let photo = thumb(deepFind(r, "accountPhoto"), target: 88)
        return Account(name: name, handle: handle, photo: photo, pageId: pageId, selected: true)
    }

    func accounts() async throws -> [Account] {
        let r = try await call("account/accounts_list", ["requestType": "ACCOUNTS_LIST_REQUEST_TYPE_CHANNEL_SWITCHER", "callCircumstance": "SWITCHING_USERS_FULL"])
        return deepAll(r, "accountItem").map { d in
            let a = d.obj("accountItem") ?? [:]
            return Account(name: text(a["accountName"]), handle: text(a["channelHandle"]), photo: thumb(a["accountPhoto"], target: 88),
                           pageId: deepFind(a["serviceEndpoint"], "pageId") as? String, selected: (a["isSelected"] as? Bool) ?? false)
        }.filter { !$0.name.isEmpty }
    }

    // MARK: actions

    func rate(_ videoId: String, _ action: String) async throws {
        let ep = action == "like" ? "like/like" : action == "dislike" ? "like/dislike" : "like/removelike"
        _ = try await call(ep, ["target": ["videoId": videoId]])
    }

    func subscribe(_ channelId: String, _ on: Bool) async throws {
        _ = try await call(on ? "subscription/subscribe" : "subscription/unsubscribe", ["channelIds": [channelId]])
    }

    @discardableResult
    func createPlaylist(_ title: String, videoIds: [String] = []) async throws -> String? {
        let r = try await call("playlist/create", ["title": title, "videoIds": videoIds, "privacyStatus": "PRIVATE"])
        return r.str("playlistId")
    }

    func addToPlaylist(_ playlistId: String, _ videoId: String) async throws {
        _ = try await call("browse/edit_playlist", ["playlistId": playlistId, "actions": [["action": "ACTION_ADD_VIDEO", "addedVideoId": videoId]]])
    }

    func removeFromPlaylist(_ playlistId: String, _ videoId: String) async throws {
        _ = try await call("browse/edit_playlist", ["playlistId": playlistId, "actions": [["action": "ACTION_REMOVE_VIDEO_BY_VIDEO_ID", "removedVideoId": videoId]]])
    }

    func renamePlaylist(_ playlistId: String, _ name: String) async throws {
        _ = try await call("browse/edit_playlist", ["playlistId": playlistId, "actions": [["action": "ACTION_SET_PLAYLIST_NAME", "playlistName": name]]])
    }

    func deletePlaylist(_ playlistId: String) async throws {
        _ = try await call("playlist/delete", ["playlistId": playlistId])
    }

    // MARK: streams

    struct Stream { var url: URL; var title: String; var author: String; var length: Double; var thumb: String; var live: Bool }

    /// HLS stream for a video. YouTube still serves HLS to Safari and the iOS app
    /// without the special tokens it now demands for other stream types.
    func stream(_ videoId: String) async throws -> Stream {
        var lastError = "No stream available"
        for attempt in 0..<2 {
            do {
                let r = attempt == 0 ? try await playerWebSafari(videoId) : try await playerIOS(videoId)
                let status = r.at("playabilityStatus.status") as? String ?? "OK"
                if status != "OK" {
                    lastError = (r.at("playabilityStatus.reason") as? String) ?? status
                    continue
                }
                guard let hls = r.at("streamingData.hlsManifestUrl") as? String, let url = URL(string: hls) else { lastError = "No HLS stream"; continue }
                let vd = r.obj("videoDetails") ?? [:]
                return Stream(url: url, title: vd.str("title") ?? "", author: vd.str("author") ?? "",
                              length: Double(vd.str("lengthSeconds") ?? "0") ?? 0, thumb: thumb(vd["thumbnail"], target: 720),
                              live: (vd["isLive"] as? Bool) ?? false)
            } catch { lastError = error.localizedDescription }
        }
        throw YTError(message: lastError)
    }

    private func playerWebSafari(_ id: String) async throws -> J {
        try await call("player", ["videoId": id, "contentCheckOk": true, "racyCheckOk": true,
                                  "playbackContext": ["contentPlaybackContext": ["html5Preference": "HTML5_PREF_WANTS"]]])
    }

    private func playerIOS(_ id: String) async throws -> J {
        await loadConfig()
        var req = URLRequest(url: URL(string: "https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false")!)
        req.httpMethod = "POST"
        let body: J = ["videoId": id, "contentCheckOk": true, "racyCheckOk": true,
                       "context": ["client": ["clientName": "IOS", "clientVersion": "20.10.4", "deviceMake": "Apple", "deviceModel": "iPhone16,2",
                                              "osName": "iPhone", "osVersion": "18.3.2.22D82", "hl": "en", "gl": "US", "visitorData": visitorData] as J]]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.iosUA, forHTTPHeaderField: "User-Agent")
        req.setValue("5", forHTTPHeaderField: "X-Youtube-Client-Name")
        req.setValue("20.10.4", forHTTPHeaderField: "X-Youtube-Client-Version")
        if !visitorData.isEmpty { req.setValue(visitorData, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        let (data, _) = try await anonSession.data(for: req)
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? J else { throw YTError(message: "Bad player response") }
        return json
    }

    // MARK: YouTube Music

    func musicHome() async throws -> [Shelf] {
        let r = try await browse("FEmusic_home", client: .music)
        var secs = Parser.sections(r["contents"])
        // Load a couple more rows of the home page.
        var token = Self.musicToken(r)
        var n = 0
        while let t = token, n < 2 {
            n += 1
            guard let m = try? await call("browse", ["continuation": t], client: .music) else { break }
            secs += Parser.sections(m["continuationContents"])
            token = Self.musicToken(m)
        }
        return secs.filter { !$0.items.isEmpty }
    }

    static func musicToken(_ r: J) -> String? {
        if let d = deepFind(r, "nextContinuationData") as? J { return d.str("continuation") }
        return nextToken(r)
    }

    func musicSearch(_ q: String) async throws -> [Shelf] {
        let r = try await call("search", ["query": q], client: .music)
        var secs = Parser.sections(r["contents"])
        if let top = deepFind(r["contents"], "musicCardShelfRenderer") as? J, let it = Self.topResult(top) {
            secs.insert(Shelf(title: "Top Result", items: [it]), at: 0)
        }
        return secs
    }

    static func topResult(_ top: J) -> Item? {
        let title = text(top["title"])
        let sub = text(top["subtitle"])
        let art = thumb(top["thumbnail"], target: 400)
        let nav = (top.obj("title")?.arr("runs").first as? J)?["navigationEndpoint"] ?? top["onTap"]
        if let vid = deepFind(nav, "videoId") as? String { return Item(kind: .song, id: vid, title: title, subtitle: sub, thumb: art, channel: sub.components(separatedBy: " • ").dropFirst().first ?? "") }
        let bid = Parser.browseId(nav)
        guard !bid.isEmpty else { return nil }
        let pt = Parser.pageType(nav)
        if pt.contains("ARTIST") || bid.hasPrefix("UC") { return Item(kind: .artist, id: bid, title: title, subtitle: sub, thumb: art) }
        if pt.contains("ALBUM") { return Item(kind: .album, id: bid, title: title, subtitle: sub, thumb: art) }
        return Item(kind: .playlist, id: bid.hasPrefix("VL") ? String(bid.dropFirst(2)) : bid, title: title, subtitle: sub, thumb: art)
    }

    func musicLibrary() async throws -> (playlists: [Item], albums: [Item], artists: [Item]) {
        let pp = try? await browse("FEmusic_liked_playlists", client: .music)
        let aa = try? await browse("FEmusic_liked_albums", client: .music)
        let rr = try? await browse("FEmusic_library_corpus_track_artists", client: .music)
        return (Parser.items(pp?["contents"]).filter { $0.kind == .playlist && $0.id != "LM" },
                Parser.items(aa?["contents"]).filter { $0.kind == .album },
                Parser.items(rr?["contents"]).filter { $0.kind == .artist })
    }

    func musicPlaylist(_ id: String) async throws -> ListPage {
        let r = try await browse(id.hasPrefix("VL") ? id : "VL" + id, client: .music)
        let header = deepFind(r, "musicResponsiveHeaderRenderer") ?? deepFind(r, "musicDetailHeaderRenderer") ?? deepFind(r, "musicEditablePlaylistDetailHeaderRenderer") ?? r["header"]
        var title = text((header as? J)?["title"])
        if title.isEmpty { title = text(deepFind(header, "title")) }
        if title.isEmpty && id == "LM" { title = "Liked Songs" }
        let sub = [text((header as? J)?["straplineTextOne"]), text((header as? J)?["subtitle"]), text((header as? J)?["secondSubtitle"])].filter { !$0.isEmpty }.joined(separator: " • ")
        let items = Parser.items(r["contents"]).filter { $0.kind == .song }
        let owned = deepFind(r, "musicEditablePlaylistDetailHeaderRenderer") != nil || "\(header ?? "")".contains("PLAYLIST_EDIT")
        return ListPage(title: title, subtitle: sub, thumb: thumb(header, target: 544), items: items, continuation: Self.musicToken(r), owned: owned)
    }

    func musicMore(_ token: String) async throws -> [Item] {
        let r = try await call("browse", ["continuation": token], client: .music)
        return Parser.items(r["continuationContents"] ?? r["onResponseReceivedActions"] ?? r).filter { $0.kind == .song }
    }

    func album(_ id: String) async throws -> ListPage {
        let r = try await browse(id, client: .music)
        let header = deepFind(r, "musicResponsiveHeaderRenderer") ?? deepFind(r, "musicDetailHeaderRenderer")
        let h = header as? J
        let art = thumb(header, target: 544)
        let artist = text(h?["straplineTextOne"])
        let items = Parser.items(r["contents"]).filter { $0.kind == .song }.map { s -> Item in
            var x = s
            if x.thumb.isEmpty { x.thumb = art }
            if x.channel.isEmpty { x.channel = artist }
            return x
        }
        return ListPage(title: text(h?["title"]), subtitle: [artist, text(h?["subtitle"])].filter { !$0.isEmpty }.joined(separator: " • "), thumb: art, items: items)
    }

    func artist(_ id: String) async throws -> (title: String, subtitle: String, thumb: String, sections: [Shelf]) {
        let r = try await browse(id, client: .music)
        let header = deepFind(r["header"], "musicImmersiveHeaderRenderer") ?? deepFind(r["header"], "musicVisualHeaderRenderer") ?? r["header"]
        let h = header as? J
        return (text(h?["title"]), text(deepFind(h?["subscriptionButton"], "subscriberCountText")), thumb(header, target: 900), Parser.sections(r["contents"]))
    }

    /// Radio / "up next" queue that follows a song.
    func upNext(_ videoId: String) async throws -> [Item] {
        let r = try await call("next", ["videoId": videoId, "playlistId": "RDAMVM" + videoId, "isAudioOnly": true], client: .music)
        return Parser.items(deepFind(r, "playlistPanelRenderer")).filter { $0.kind == .song }
    }

    func lyrics(_ videoId: String) async throws -> String {
        let r = try await call("next", ["videoId": videoId, "isAudioOnly": true], client: .music)
        guard let id = deepAll(r, "browseId").compactMap({ $0["browseId"] as? String }).first(where: { $0.hasPrefix("MPLYt") }) else { return "" }
        let l = try await browse(id, client: .music)
        return text(deepFind(l, "musicDescriptionShelfRenderer").flatMap { ($0 as? J)?["description"] })
    }
}
