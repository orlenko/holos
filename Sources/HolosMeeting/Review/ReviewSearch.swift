import Foundation

/// Review filters by turn. A space inserted between turns for display cannot complete a search phrase.
public struct ReviewSearch: Equatable, Sendable {
    private let needle: String

    public init(_ query: String) {
        needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isEmpty: Bool { needle.isEmpty }

    private func next(in text: NSString, from start: Int) -> NSRange? {
        let remaining = NSRange(location: start, length: text.length - start)
        let hit = text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive], range: remaining)
        return hit.location != NSNotFound && hit.length > 0 ? hit : nil
    }

    func matches(_ text: String) -> Bool {
        isEmpty || next(in: text as NSString, from: 0) != nil
    }

    /// TextKit offsets in the paragraph made by joining these nonempty turns with a single space.
    public func ranges(in turns: [String]) -> [NSRange] {
        guard !isEmpty else { return [] }
        var ranges: [NSRange] = []
        var offset = 0
        for turn in turns {
            let text = turn as NSString
            var start = 0
            while start < text.length, let hit = next(in: text, from: start) {
                ranges.append(NSRange(location: offset + hit.location, length: hit.length))
                start = NSMaxRange(hit)
            }
            offset += text.length + 1
        }
        return ranges
    }
}
