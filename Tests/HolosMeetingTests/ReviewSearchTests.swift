import Foundation
import Testing
@testable import HolosMeeting

@Test func searchUsesTheDisplayedLengthsOfEveryMatchInEachTurn() {
    let search = ReviewSearch("  cafe\n")
    let turns = ["🌱 Café, CAFE", "cafe\u{301}."]
    let text = turns.joined(separator: " ") as NSString
    let ranges = search.ranges(in: turns)
    #expect(ranges == [NSRange(location: 3, length: 4), NSRange(location: 9, length: 4),
                       NSRange(location: 14, length: 5)])
    #expect(ranges.map { text.substring(with: $0) } == ["Café", "CAFE", "cafe\u{301}"])
    #expect(turns.allSatisfy(search.matches))
}

@Test func searchPhrasesStayWithinTheTurnThatMatched() {
    let search = ReviewSearch("end start")
    #expect(search.ranges(in: ["end", "start end start"]) == [NSRange(location: 10, length: 9)])
    #expect(ReviewSearch(" \n ").ranges(in: ["two words"]).isEmpty)
    #expect(ReviewSearch("a").ranges(in: ["aa"]).count == 2)
}
