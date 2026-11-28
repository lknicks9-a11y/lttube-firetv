import Foundation

/// Loose helpers for YouTube's (very nested, often-changing) JSON.
typealias J = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func obj(_ k: String) -> J? { self[k] as? J }
    func arr(_ k: String) -> [Any] { self[k] as? [Any] ?? [] }
    func str(_ k: String) -> String? { self[k] as? String }

    /// Follow a path like "a.b.0.c".
    func at(_ path: String) -> Any? {
        var cur: Any? = self
        for part in path.split(separator: ".") {
            if let i = Int(part), let a = cur as? [Any] {
                cur = i < a.count ? a[i] : nil
            } else if let d = cur as? J {
                cur = d[String(part)]
            } else {
                return nil
            }
        }
        return cur
    }
}

/// Text from {simpleText}, {runs:[{text}]}, {content} or a plain string.
func text(_ any: Any?) -> String {
    guard let any else { return "" }
    if let s = any as? String { return s }
    guard let d = any as? J else { return "" }
    if let s = d["simpleText"] as? String { return s }
    if let s = d["content"] as? String { return s }
    if let runs = d["runs"] as? [Any] {
        return runs.compactMap { ($0 as? J)?["text"] as? String }.joined()
    }
    if let t = d["text"] { return text(t) }
    return ""
}

/// Breadth-first search for the first value under `key`.
func deepFind(_ root: Any?, _ key: String, maxDepth: Int = 40) -> Any? {
    var queue: [(Any, Int)] = []
    if let root { queue.append((root, 0)) }
    var i = 0
    while i < queue.count {
        let (n, d) = queue[i]; i += 1
        if d > maxDepth { continue }
        if let dict = n as? J {
            if let v = dict[key] { return v }
            for v in dict.values where v is J || v is [Any] { queue.append((v, d + 1)) }
        } else if let a = n as? [Any] {
            for v in a where v is J || v is [Any] { queue.append((v, d + 1)) }
        }
    }
    return nil
}

/// Every dictionary that has `key`, depth-first, in document order.
func deepAll(_ root: Any?, _ key: String, maxDepth: Int = 60) -> [J] {
    var out: [J] = []
    func walk(_ n: Any, _ d: Int) {
        if d > maxDepth { return }
        if let dict = n as? J {
            if dict[key] != nil { out.append(dict) }
            for v in dict.values where v is J || v is [Any] { walk(v, d + 1) }
        } else if let a = n as? [Any] {
            for v in a { walk(v, d + 1) }
        }
    }
    if let root { walk(root, 0) }
    return out
}

/// Best thumbnail URL from any structure containing [{url,width}] arrays.
func thumb(_ any: Any?, target: Int = 480) -> String {
    guard let any else { return "" }
    var lists: [[J]] = []
    func walk(_ n: Any, _ d: Int) {
        if d > 8 || !lists.isEmpty { return }
        if let a = n as? [Any], let first = a.first as? J, first["url"] is String {
            lists.append(a.compactMap { $0 as? J }); return
        }
        if let dict = n as? J {
            for k in ["thumbnails", "sources", "image", "thumbnail", "musicThumbnailRenderer", "thumbnailViewModel", "contentImage", "collectionThumbnailViewModel", "primaryThumbnail", "avatar", "avatarViewModel", "decoratedAvatarViewModel", "croppedSquareThumbnailRenderer", "thumbnailRenderer"] {
                if let v = dict[k] { walk(v, d + 1) }
            }
            if lists.isEmpty { for (k, v) in dict where !["navigationEndpoint", "menu", "onTap", "rendererContext"].contains(k) { if v is J || v is [Any] { walk(v, d + 1) } } }
        } else if let a = n as? [Any] {
            for v in a { walk(v, d + 1) }
        }
    }
    walk(any, 0)
    guard let list = lists.first, !list.isEmpty else { return "" }
    let sorted = list.sorted { ($0["width"] as? Int ?? 0) < ($1["width"] as? Int ?? 0) }
    let pick = sorted.first { ($0["width"] as? Int ?? 0) >= target } ?? sorted.last!
    var url = pick["url"] as? String ?? ""
    if url.hasPrefix("//") { url = "https:" + url }
    return url
}

/// Larger artwork for YouTube Music / channel images.
func bigArt(_ url: String, size: Int = 544) -> String {
    if let r = url.range(of: #"=w\d+-h\d+[^/]*$"#, options: .regularExpression) {
        return url.replacingCharacters(in: r, with: "=w\(size)-h\(size)-l90-rj")
    }
    if let r = url.range(of: #"=s\d+[^/]*$"#, options: .regularExpression) {
        return url.replacingCharacters(in: r, with: "=s\(size)")
    }
    return url
}

func seconds(fromClock s: String) -> Int {
    let parts = s.split(separator: ":").compactMap { Int($0) }
    guard !parts.isEmpty, parts.count == s.split(separator: ":").count else { return 0 }
    return parts.reduce(0) { $0 * 60 + $1 }
}

func clock(_ secs: Double) -> String {
    guard secs.isFinite, secs >= 0 else { return "0:00" }
    let s = Int(secs)
    let h = s / 3600, m = (s % 3600) / 60, x = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, x) : String(format: "%d:%02d", m, x)
}
