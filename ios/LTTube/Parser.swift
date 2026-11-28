import Foundation

/// Turns YouTube / YouTube Music renderer JSON into `Item`s.
enum Parser {
    static let skipKeys: Set<String> = ["navigationEndpoint", "menu", "onTap", "rendererContext", "serviceEndpoint", "trackingParams", "loggingDirectives", "thumbnailOverlays", "frameworkUpdates", "responseContext", "topbar", "microformat", "playerOverlays", "onResponseReceivedEndpoints"]

    static func browseId(_ any: Any?) -> String { (deepFind(any, "browseId") as? String) ?? "" }

    static func channelBrowseId(_ any: Any?) -> String {
        for d in deepAll(any, "browseId", maxDepth: 12) {
            if let b = d["browseId"] as? String, b.hasPrefix("UC") { return b }
        }
        return ""
    }

    static func pageType(_ any: Any?) -> String { (deepFind(any, "pageType") as? String) ?? "" }

    // MARK: single renderers

    static func item(_ key: String, _ r: J) -> Item? {
        switch key {
        case "videoRenderer", "gridVideoRenderer", "compactVideoRenderer", "playlistVideoRenderer", "videoCardRenderer":
            guard let vid = r.str("videoId") else { return nil }
            let owner = r.obj("ownerText") ?? r.obj("shortBylineText") ?? r.obj("longBylineText")
            let len = text(r["lengthText"])
            let live = (r.arr("badges") + r.arr("thumbnailOverlays")).contains { "\($0)".contains("LIVE") }
            let parts = [text(owner), text(r["shortViewCountText"]).isEmpty ? text(r["viewCountText"]) : text(r["shortViewCountText"]), text(r["publishedTimeText"])].filter { !$0.isEmpty }
            return Item(kind: .video, id: vid, title: text(r["title"]), subtitle: parts.joined(separator: " • "), thumb: thumb(r["thumbnail"]),
                        duration: live ? "LIVE" : (len.isEmpty ? overlayTime(r) : len), channel: text(owner), channelId: channelBrowseId(owner), live: live)
        case "playlistPanelVideoRenderer":
            guard let vid = r.str("videoId") else { return nil }
            let byline = r.obj("longBylineText") ?? r.obj("shortBylineText")
            let runs = (byline?.arr("runs") ?? []).compactMap { $0 as? J }
            let artist = runs.first.map { text($0) } ?? ""
            return Item(kind: .song, id: vid, title: text(r["title"]), subtitle: text(byline), thumb: thumb(r["thumbnail"], target: 226),
                        duration: text(r["lengthText"]), channel: artist, artistId: channelBrowseId(byline))
        case "reelItemRenderer":
            guard let vid = r.str("videoId") else { return nil }
            return Item(kind: .short, id: vid, title: text(r["headline"]), subtitle: text(r["viewCountText"]), thumb: thumb(r["thumbnail"]), duration: "Short")
        case "shortsLockupViewModel":
            var vid = (deepFind(r["onTap"], "videoId") as? String) ?? ""
            if vid.isEmpty, let e = r.str("entityId") { vid = e.replacingOccurrences(of: "shorts-shelf-item-", with: "") }
            guard vid.count == 11 else { return nil }
            let md = r.obj("overlayMetadata")
            return Item(kind: .short, id: vid, title: text(md?["primaryText"]), subtitle: text(md?["secondaryText"]),
                        thumb: thumb(r["thumbnail"]).isEmpty ? "https://i.ytimg.com/vi/\(vid)/oardefault.jpg" : thumb(r["thumbnail"]), duration: "Short")
        case "lockupViewModel":
            guard let cid = r.str("contentId") else { return nil }
            let ct = r.str("contentType") ?? ""
            let md = r.at("metadata.lockupMetadataViewModel") as? J
            let title = text(md?["title"])
            let rows = (md?.at("metadata.contentMetadataViewModel.metadataRows") as? [Any] ?? []).compactMap { $0 as? J }
            let parts = rows.flatMap { ($0["metadataParts"] as? [Any] ?? []).compactMap { text(($0 as? J)?["text"]) } }.filter { !$0.isEmpty }
            let img = thumb(r["contentImage"])
            if ct.contains("VIDEO") {
                let ch = parts.first ?? ""
                return Item(kind: .video, id: cid, title: title, subtitle: parts.joined(separator: " • "), thumb: img,
                            duration: badgeText(r["contentImage"]), channel: ch, channelId: channelBrowseId(md?["image"] ?? md))
            }
            if ct.contains("PLAYLIST") || ct.contains("ALBUM") || ct.contains("PODCAST") {
                return Item(kind: .playlist, id: cid.hasPrefix("VL") ? String(cid.dropFirst(2)) : cid, title: title, subtitle: parts.joined(separator: " • "), thumb: img)
            }
            if ct.contains("CHANNEL") {
                return Item(kind: .channel, id: cid, title: title, subtitle: parts.joined(separator: " • "), thumb: img)
            }
            return nil
        case "playlistRenderer", "gridPlaylistRenderer", "compactPlaylistRenderer", "radioRenderer", "gridRadioRenderer":
            guard let pid = r.str("playlistId") else { return nil }
            return Item(kind: .playlist, id: pid, title: text(r["title"]), subtitle: [text(r["shortBylineText"]), text(r["videoCountText"])].filter { !$0.isEmpty }.joined(separator: " • "),
                        thumb: thumb(r["thumbnail"] ?? r["thumbnails"] ?? r["thumbnailRenderer"]))
        case "channelRenderer", "gridChannelRenderer":
            guard let cid = r.str("channelId") else { return nil }
            let sub = [text(r["subscriberCountText"]), text(r["videoCountText"])].filter { !$0.isEmpty }.joined(separator: " • ")
            return Item(kind: .channel, id: cid, title: text(r["title"]), subtitle: sub, thumb: thumb(r["thumbnail"], target: 176))
        case "musicResponsiveListItemRenderer":
            return musicListItem(r)
        case "musicTwoRowItemRenderer":
            return musicTwoRow(r)
        default:
            return nil
        }
    }

    static func overlayTime(_ r: J) -> String {
        for d in deepAll(r["thumbnailOverlays"], "thumbnailOverlayTimeStatusRenderer") {
            let t = text(d.obj("thumbnailOverlayTimeStatusRenderer")?["text"])
            if !t.isEmpty { return t }
        }
        return ""
    }

    static func badgeText(_ any: Any?) -> String {
        for d in deepAll(any, "thumbnailBadgeViewModel") {
            let t = text(d.obj("thumbnailBadgeViewModel")?["text"])
            if t.contains(":") || t == "LIVE" { return t }
        }
        return ""
    }

    static func musicListItem(_ r: J) -> Item? {
        let cols = r.arr("flexColumns").compactMap { ($0 as? J)?.obj("musicResponsiveListItemFlexColumnRenderer") }
        guard let first = cols.first else { return nil }
        let title = text(first["text"])
        let rest = cols.dropFirst().map { text($0["text"]) }.filter { !$0.isEmpty }
        let subtitle = rest.joined(separator: " • ")
        let art = thumb(r["thumbnail"], target: 120)
        let fixed = r.arr("fixedColumns").compactMap { ($0 as? J)?.obj("musicResponsiveListItemFixedColumnRenderer") }
        let dur = fixed.map { text($0["text"]) }.first { $0.contains(":") } ?? ""
        let artistRun = cols.dropFirst().first.flatMap { ($0.obj("text")?.arr("runs") ?? []).compactMap { $0 as? J }.first }
        let artistId = cols.dropFirst().compactMap { channelBrowseId($0["text"]) }.first { !$0.isEmpty } ?? ""
        let artistName = artistRun.map { text($0) } ?? (rest.first ?? "")
        if let vid = (r.at("playlistItemData.videoId") as? String) ?? (deepFind(r["overlay"], "videoId") as? String) ?? (deepFind(first, "videoId") as? String) {
            return Item(kind: .song, id: vid, title: title, subtitle: subtitle, thumb: art, duration: dur, channel: artistName, artistId: artistId)
        }
        let nav = r["navigationEndpoint"]
        let bid = browseId(nav)
        guard !bid.isEmpty else { return nil }
        let pt = pageType(nav)
        if pt.contains("ARTIST") || pt.contains("USER_CHANNEL") { return Item(kind: .artist, id: bid, title: title, subtitle: subtitle, thumb: art) }
        if pt.contains("ALBUM") { return Item(kind: .album, id: bid, title: title, subtitle: subtitle, thumb: art) }
        return Item(kind: .playlist, id: bid.hasPrefix("VL") ? String(bid.dropFirst(2)) : bid, title: title, subtitle: subtitle, thumb: art)
    }

    static func musicTwoRow(_ r: J) -> Item? {
        let title = text(r["title"])
        let subtitle = text(r["subtitle"])
        let art = thumb(r["thumbnailRenderer"], target: 226)
        let nav = r["navigationEndpoint"] as? J
        if let vid = nav?.at("watchEndpoint.videoId") as? String {
            let runs = (r.obj("subtitle")?.arr("runs") ?? []).compactMap { $0 as? J }
            let artist = runs.first { browseId($0).hasPrefix("UC") }.map { text($0) } ?? subtitle
            return Item(kind: .song, id: vid, title: title, subtitle: subtitle, thumb: art, channel: artist, artistId: channelBrowseId(r["subtitle"]))
        }
        let bid = browseId(nav)
        guard !bid.isEmpty else {
            if let pl = deepFind(nav, "playlistId") as? String { return Item(kind: .playlist, id: pl, title: title, subtitle: subtitle, thumb: art) }
            return nil
        }
        let pt = pageType(nav)
        if pt.contains("ARTIST") || pt.contains("USER_CHANNEL") { return Item(kind: .artist, id: bid, title: title, subtitle: subtitle, thumb: art) }
        if pt.contains("ALBUM") { return Item(kind: .album, id: bid, title: title, subtitle: subtitle, thumb: art) }
        return Item(kind: .playlist, id: bid.hasPrefix("VL") ? String(bid.dropFirst(2)) : bid, title: title, subtitle: subtitle, thumb: art)
    }

    static let rendererKeys: [String] = ["videoRenderer", "gridVideoRenderer", "compactVideoRenderer", "playlistVideoRenderer", "videoCardRenderer", "playlistPanelVideoRenderer", "reelItemRenderer", "shortsLockupViewModel", "lockupViewModel", "playlistRenderer", "gridPlaylistRenderer", "compactPlaylistRenderer", "radioRenderer", "gridRadioRenderer", "channelRenderer", "gridChannelRenderer", "musicResponsiveListItemRenderer", "musicTwoRowItemRenderer"]

    // MARK: collecting

    /// Every item under `root`, in order, de-duplicated.
    static func items(_ root: Any?) -> [Item] {
        var out: [Item] = []
        var seen = Set<String>()
        func walk(_ n: Any, _ d: Int) {
            if d > 70 { return }
            if let dict = n as? J {
                for k in rendererKeys {
                    if let r = dict[k] as? J {
                        if let it = item(k, r), !it.title.isEmpty || it.kind == .short, !seen.contains(it.uid) {
                            seen.insert(it.uid); out.append(it)
                        }
                        return
                    }
                }
                for (k, v) in dict where !skipKeys.contains(k) && (v is J || v is [Any]) { walk(v, d + 1) }
            } else if let a = n as? [Any] {
                for v in a { walk(v, d + 1) }
            }
        }
        if let root { walk(root, 0) }
        return out
    }

    static let shelfKeys = ["musicCarouselShelfRenderer", "musicShelfRenderer", "musicImmersiveCarouselShelfRenderer", "richShelfRenderer", "shelfRenderer", "reelShelfRenderer", "gridRenderer", "musicPlaylistShelfRenderer", "horizontalCardListRenderer", "itemSectionRenderer", "richSectionRenderer"]

    static func sectionTitle(_ r: J) -> String {
        let candidates: [Any?] = [r.at("header.musicCarouselShelfBasicHeaderRenderer.title"), r["title"], r.at("header.musicImmersiveCarouselShelfBasicHeaderRenderer.title"),
                                  r.at("header.gridHeaderRenderer.title"), r.at("header.richListHeaderRenderer.title"), r.at("header.shelfHeaderRenderer.title"),
                                  r.at("content.richShelfRenderer.title"), r.at("header.cardCollectionRenderer.title")]
        for c in candidates { let t = text(c); if !t.isEmpty { return t } }
        return ""
    }

    /// Group items into titled sections (shelves).
    static func sections(_ root: Any?) -> [Shelf] {
        var out: [Shelf] = []
        var used = Set<String>()
        func walk(_ n: Any, _ d: Int) {
            if d > 40 { return }
            if let dict = n as? J {
                for k in shelfKeys {
                    if let r = dict[k] as? J {
                        let title = sectionTitle(r)
                        let found = items(r).filter { !used.contains($0.uid) }
                        // Containers like itemSectionRenderer may hold several titled shelves: look inside first.
                        if (k == "itemSectionRenderer" || k == "richSectionRenderer"), title.isEmpty {
                            let before = out.count
                            for (kk, v) in r where !skipKeys.contains(kk) { walk(v, d + 1) }
                            if out.count > before { return }
                        }
                        if !found.isEmpty {
                            found.forEach { used.insert($0.uid) }
                            out.append(Shelf(title: title, items: found))
                        }
                        return
                    }
                }
                for (k, v) in dict where !skipKeys.contains(k) && (v is J || v is [Any]) { walk(v, d + 1) }
            } else if let a = n as? [Any] {
                for v in a { walk(v, d + 1) }
            }
        }
        if let root { walk(root, 0) }
        return out
    }

    static func continuation(_ root: Any?) -> String? {
        for d in deepAll(root, "continuationCommand") {
            if let t = d.obj("continuationCommand")?.str("token") { return t }
        }
        if let t = deepFind(root, "nextContinuationData").flatMap({ ($0 as? J)?.str("continuation") }) { return t }
        if let t = deepFind(root, "continuation") as? String { return t }
        return nil
    }

    /// Playlists from the raw library page (lockups and grid renderers).
    static func playlists(_ root: Any?) -> [Item] {
        items(root).filter { $0.kind == .playlist && !["LL", "WL", "LM"].contains($0.id) }
    }
}
