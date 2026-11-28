import Foundation

enum ItemKind: String, Codable, Hashable {
    case video, short, playlist, channel, song, album, artist
}

struct Item: Identifiable, Hashable, Codable {
    var kind: ItemKind
    var id: String
    var title: String
    var subtitle: String = ""
    var thumb: String = ""
    var duration: String = ""
    var channel: String = ""
    var channelId: String = ""
    var artistId: String = ""
    var live: Bool = false

    var uid: String { kind.rawValue + ":" + id }
    var isPlayable: Bool { kind == .video || kind == .short || kind == .song }
    var thumbURL: URL? {
        if !thumb.isEmpty { return URL(string: kind == .song || kind == .album || kind == .artist ? bigArt(thumb, size: 400) : thumb) }
        if kind == .video || kind == .short || kind == .song { return URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg") }
        return nil
    }
    var artist: String { channel.isEmpty ? (subtitle.components(separatedBy: " • ").first ?? subtitle) : channel }
}

struct Shelf: Identifiable, Hashable {
    let id = UUID()
    var title: String
    var items: [Item]
}

struct Feed {
    var items: [Item] = []
    var sections: [Shelf] = []
    var continuation: String?
}

struct VideoDetails {
    var id: String
    var title: String = ""
    var channel: String = ""
    var channelId: String = ""
    var channelThumb: String = ""
    var subscribers: String = ""
    var views: String = ""
    var published: String = ""
    var description: String = ""
    var likes: String = ""
    var liked: Bool = false
    var disliked: Bool = false
    var subscribed: Bool = false
    var related: [Item] = []
    var commentsToken: String?
}

struct ChannelPage {
    var id: String
    var title: String = ""
    var handle: String = ""
    var stats: String = ""
    var avatar: String = ""
    var banner: String = ""
    var description: String = ""
    var subscribed: Bool = false
    var tabs: [ChannelTab] = []
}

struct Comment: Identifiable, Hashable {
    let id = UUID()
    var author: String
    var avatar: String
    var text: String
    var likes: String
    var published: String
}

struct Account: Identifiable, Hashable {
    var id: String { pageId ?? "default" }
    var name: String
    var handle: String
    var photo: String
    var pageId: String?
    var selected: Bool
}

struct ListPage {
    var title: String = ""
    var subtitle: String = ""
    var thumb: String = ""
    var items: [Item] = []
    var continuation: String?
    var owned: Bool = false
}

struct ChannelTab: Hashable {
    var name: String
    var params: String
}
