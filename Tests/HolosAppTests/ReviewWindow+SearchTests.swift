import AppKit
import HolosTestSupport
import Testing
@testable import HolosApp

@MainActor
struct ReviewWindowSearchTests {
    @Test(.timeLimit(.minutes(1)))
    func changingTheSearchRepaintsEveryMatchEvenWhenTheSameParagraphStaysSelected() async throws {
        let temp = try TemporaryDirectory("review-search")
        defer { temp.remove() }
        let (review, _) = try await ReviewWindowJoinTests().open([
            .init(speaker: "system:S1", start: 0, words: ["One", "tÉst,", "then"]),
            .init(speaker: "system:S1", start: 2, words: ["another", "TEST."]),
            .init(speaker: "system:S2", start: 5, words: ["Unrelated", "text."]),
        ], root: temp.url)

        func search(_ query: String) throws -> TurnCellView {
            review.searchField.stringValue = query
            review.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: review.searchField))
            review.turnList.table.layoutSubtreeIfNeeded()
            return try TurnListViewTests.cell(review.turnList, row: 0)
        }

        let row = try search(" test ")
        #expect(review.turnList.table.numberOfRows == 1)
        #expect(review.turnList.selectedTurnIDs == ["T1", "T2"])
        let text = row.bodyText
        let storage = try #require(text.textStorage)
        #expect(storage.string == "One tÉst, then another TEST.")
        #expect(highlights(row) == ["tÉst", "TEST"])
        row.backgroundStyle = .emphasized
        #expect(storage.attribute(.foregroundColor, at: 4, effectiveRange: nil) as? NSColor == .black)
        row.setPlaying(true, word: 1)
        let layout = try #require(text.layoutManager)
        #expect(layout.temporaryAttribute(.backgroundColor, atCharacterIndex: 4, effectiveRange: nil) == nil)
        #expect(layout.temporaryAttribute(.underlineStyle, atCharacterIndex: 4, effectiveRange: nil) != nil)
        row.setPlaying(false, word: nil)
        #expect(highlights(row) == ["tÉst", "TEST"])
        #expect(try highlights(search("then")) == ["then"])
        #expect(try highlights(search("es")) == ["És", "ES"])
        #expect(try highlights(search("")) == [])
        #expect(review.turnList.table.numberOfRows == 2)
        await review.closeAndWait()
    }

    private func highlights(_ row: TurnCellView) -> [String] {
        guard let storage = row.bodyText.textStorage else { return [] }
        var hits: [String] = []
        storage.enumerateAttribute(.backgroundColor, in: NSRange(location: 0, length: storage.length)) { color, range, _ in
            if color != nil { hits.append((storage.string as NSString).substring(with: range)) }
        }
        return hits
    }
}
