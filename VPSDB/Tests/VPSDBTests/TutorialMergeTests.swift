import Foundation
import Testing

@testable import VPSDB

struct TutorialMergeTests {

    let youtube = URL(string: "https://www.youtube.com/watch?v=afIOXq040dM")!
    let otherYoutube = URL(string: "https://www.youtube.com/watch?v=zzzzzzzzzzz")!
    let page = URL(string: "https://pinballprimer.github.io/flash_gordon.html")!
    let otherPage = URL(string: "https://pinballprimer.github.io/flash_gordon_2.html")!
    let otherSite = URL(string: "https://example.com/flash")!

    func tutorial(youtubeId: String? = nil, url: URL? = nil, author: String = "Someone")
        -> Tutorial
    {
        Tutorial(
            id: newId(),
            gameResource: GameResourceCommon(
                createdAt: Date(timeIntervalSince1970: 1000), updatedAt: Date(),
                comment: nil, game: GameRef(game: flashGordon), urls: [],
                authors: [Author(name: author)], version: nil),
            youtubeId: youtubeId, url: url, title: "Title")
    }

    @Test func youtubeIntoURLOnly() {
        let existing = tutorial(url: page)
        #expect(existing.shouldMerge(normalizedURL: youtube, canonicalAuthor: "Someone") == .add)

        var merged = existing
        let incoming = tutorial(youtubeId: "afIOXq040dM")
        #expect(merged.mergeURL(other: incoming) == .add)
        #expect(merged.youtubeId == "afIOXq040dM")
        #expect(merged.url == page)
    }

    @Test func urlIntoYoutubeOnly() {
        let existing = tutorial(youtubeId: "afIOXq040dM")
        #expect(existing.shouldMerge(normalizedURL: page, canonicalAuthor: "Someone") == .add)

        var merged = existing
        #expect(merged.mergeURL(other: tutorial(url: page)) == .add)
        #expect(merged.youtubeId == "afIOXq040dM")
        #expect(merged.url == page)
    }

    @Test func noMerge() {
        let full = tutorial(youtubeId: "afIOXq040dM", url: page)
        // already have it / a different video is a different tutorial
        #expect(full.shouldMerge(normalizedURL: youtube, canonicalAuthor: "Someone") == nil)
        #expect(full.shouldMerge(normalizedURL: otherYoutube, canonicalAuthor: "Someone") == nil)
        #expect(full.shouldMerge(normalizedURL: page, canonicalAuthor: "Someone") == nil)
        // url slot taken by another site
        #expect(full.shouldMerge(normalizedURL: otherSite, canonicalAuthor: "Someone") == nil)
        // different author
        #expect(
            tutorial(url: page).shouldMerge(normalizedURL: youtube, canonicalAuthor: "Other")
                == nil)
    }

    @Test func replaceSameSite() {
        let existing = tutorial(youtubeId: "afIOXq040dM", url: page)
        #expect(
            existing.shouldMerge(normalizedURL: otherPage, canonicalAuthor: "Someone")
                == .replace(page))

        var merged = existing
        #expect(merged.mergeURL(other: tutorial(url: otherPage)) == .replace(page))
        #expect(merged.url == otherPage)
        #expect(merged.youtubeId == "afIOXq040dM")
    }

    @Test func gameShouldMergeURL() {
        var game = flashGordon
        let existing = tutorial(url: page)
        game.tutorials = [existing]

        // the incoming youtube tutorial has no `url` -- matched by its youtubeId
        let candidates = game.shouldMergeURL(tutorial(youtubeId: "afIOXq040dM"))
        #expect(candidates.map(\.0.id) == [existing.id])
        #expect(candidates.map(\.1) == [.add])
    }
}
