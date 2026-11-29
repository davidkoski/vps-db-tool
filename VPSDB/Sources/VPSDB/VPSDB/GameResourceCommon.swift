import Foundation
import ReerCodable

@Codable
public struct GameResourceCommon: Sendable, Equatable {
    @CustomCoding(OmitDateUnixEpoch.self) public var createdAt: Date
    @CustomCoding(OmitDateUnixEpoch.self) public var updatedAt: Date

    public var comment: String?

    @CustomCoding(OmitGameRef.self) public var game: GameRef
    @CustomCoding(OmitEmpty<[Resource]>.self) public var urls: [Resource]
    @CustomCoding(OmitEmpty<[Author]>.self) public var authors: [Author]
    public var version: String?
}

extension GameResourceCommon {
    /// Common fields for a new resource built from a scanned detail page.
    public init(detail: DetailResult, game: Game, db: Database, comment: String? = nil) {
        self.init(
            createdAt: detail.resolvedDate,
            updatedAt: Date(),
            comment: comment,
            game: GameRef(game: game),
            urls: [Resource(url: detail.normalizedURL, broken: false)],
            authors: [db.matchAuthor(name: detail.author)],
            version: cleanVersion(detail.version)
        )
    }
}

public protocol GameResource: Metadata, Equatable {
    var gameResource: GameResourceCommon { get set }
    var kind: GameResourceKind { get }

    func matches(_ query: String) -> Bool

    /// Build a new resource from a fully scanned detail page.
    init(detail: DetailResult, game: Game, db: Database)
}

extension GameResource {
    public var version: String? {
        gameResource.version
    }

    public var url: URL? {
        gameResource.urls.first?.url
    }

    public var urls: [URL] {
        gameResource.urls.map { $0.url }
    }

    public var createdAt: Date {
        gameResource.createdAt
    }

    public var updatedAt: Date {
        gameResource.updatedAt
    }

    public var gameId: String {
        gameResource.game.id
    }

    public var gameName: String {
        gameResource.game.name
    }

    public var vpsURL: URL {
        URL(
            string:
                "https://virtualpinballspreadsheet.github.io/roms?game=\(gameId)&fileType=\(kind.rawValue)&fileId=\(id)"
        )!
    }

    func matchAuthor(_ name: String) -> Author? {
        gameResource.authors.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    public func matches(_ query: String) -> Bool {
        if id == query { return true }
        if let url, url.description.lowercased().contains(query) { return true }
        if let comment = gameResource.comment, comment.lowercased().contains(query) { return true }
        if let version = gameResource.version, version.lowercased().contains(query) { return true }
        return false
    }

    public func game(_ db: Database) -> Game? {
        db.games[gameId]
    }
}

public enum MergeURLAction: Sendable, Equatable {
    case add
    case replace(URL)
}

extension GameResource {

    /// The url to merge into another resource -- for tutorials the YouTube
    /// url (they are stored by `youtubeId`) or `url`.
    var mergeSourceURL: URL? {
        if let tutorial = self as? Tutorial {
            tutorial.youtubeURL ?? tutorial.url
        } else {
            url
        }
    }

    func shouldMerge(normalizedURL: URL, canonicalAuthor: String) -> MergeURLAction? {
        let resourceFirstAuthor = canonicalizeAuthor(gameResource.authors.first?.name)
        if canonicalAuthor != resourceFirstAuthor { return nil }

        if let tutorial = self as? Tutorial {
            return tutorial.shouldMergeTutorial(normalizedURL: normalizedURL)
        }

        let site = Site(normalizedURL)
        for url in urls {
            if url == normalizedURL {
                // we already have it
                return nil
            }
            if Site(url) == site {
                // offer to replace
                return .replace(url)
            }
        }

        return .add
    }

    @discardableResult
    mutating public func mergeURL(other: any GameResource) -> MergeURLAction? {
        guard let url = other.mergeSourceURL else { return nil }

        if var tutorial = self as? Tutorial {
            let result = tutorial.mergeTutorial(url: url, createdAt: other.createdAt)
            self = tutorial as! Self
            return result
        }

        let site = Site(url)

        var replaced: URL?
        gameResource.urls = gameResource.urls.map {
            if Site($0.url) == site {
                replaced = $0.url
                return .init(url: url, broken: false)
            } else {
                return $0
            }
        }

        if replaced == nil {
            gameResource.urls.append(.init(url: url, broken: false))
        }

        if other.createdAt > self.createdAt {
            self.gameResource.createdAt = other.createdAt
        }
        if let version = other.version {
            self.gameResource.version = version
        }
        self.gameResource.updatedAt = Date()

        if let replaced {
            return .replace(replaced)
        } else {
            return .add
        }
    }

}

extension Tutorial {

    /// The YouTube watch url for `youtubeId`.
    public var youtubeURL: URL? {
        youtubeId.flatMap { URL(string: "https://www.youtube.com/watch?v=\($0)") }
    }

    /// Tutorials have two url slots -- `youtubeId` and `url` -- rather than
    /// a list: a YouTube url can go in an empty `youtubeId` (a different
    /// video is a different tutorial), any other url in an empty `url` or
    /// replace one from the same site.
    func shouldMergeTutorial(normalizedURL: URL) -> MergeURLAction? {
        if youtubeVideoId(normalizedURL) != nil {
            return youtubeId == nil ? .add : nil
        }

        guard let url else { return .add }
        if url == normalizedURL {
            // we already have it
            return nil
        }
        if Site(url) == Site(normalizedURL) {
            return .replace(url)
        }
        return nil
    }

    /// Put `url` in the matching slot -- see ``shouldMergeTutorial(normalizedURL:)``.
    mutating func mergeTutorial(url newURL: URL, createdAt: Date) -> MergeURLAction? {
        var result = MergeURLAction.add

        if let id = youtubeVideoId(newURL) {
            if let youtubeURL, youtubeId != id {
                result = .replace(youtubeURL)
            }
            youtubeId = id
        } else {
            if let url, url != newURL {
                result = .replace(url)
            }
            url = newURL
        }

        if createdAt > gameResource.createdAt {
            gameResource.createdAt = createdAt
        }
        gameResource.updatedAt = Date()
        return result
    }
}

extension Array where Element: GameResource {

    func matchAuthor(_ name: String) -> Author? {
        for item in self {
            if let author = item.matchAuthor(name) {
                return author
            }
        }
        return nil
    }

}

struct GameResourceCommonTransformer: CodingCustomizable {

    static func decode(by decoder: any Decoder, keys: [String]) throws -> GameResourceCommon {
        try GameResourceCommon(from: decoder)
    }

    static func encode(by encoder: any Encoder, key: String, value: GameResourceCommon) throws {
        try value.encode(to: encoder)
    }

}

struct OmitGameRef: CodingCustomizable {

    static func decode(by decoder: any Decoder, keys: [String]) throws -> GameRef {
        let container = try decoder.container(keyedBy: AnyCodingKey.self)

        var found = false
        for key in keys {
            guard let key = AnyCodingKey(stringValue: key) else { continue }
            if container.contains(key) {
                found = true
                break
            }
        }

        if found {
            return try container.decode(type: GameRef.self, keys: keys.map { AnyCodingKey($0) })
        }

        return GameRef(id: "", name: "")
    }

    static func encode(by encoder: any Encoder, key: String, value: GameRef) throws {
        if !value.id.isEmpty {
            var container = encoder.container(keyedBy: AnyCodingKey.self)
            try container.encode(value, forKey: .init(key))
        }
    }

}
