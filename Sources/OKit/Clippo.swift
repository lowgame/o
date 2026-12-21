import Foundation

/// clippo/history.json ile birebir aynı şema.
public struct ClipItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let content: String
    public let timestamp: Date
    public let sourceAppBundle: String?

    public init(id: UUID = UUID(), content: String, timestamp: Date = Date(), sourceAppBundle: String? = nil) {
        self.id = id
        self.content = content
        self.timestamp = timestamp
        self.sourceAppBundle = sourceAppBundle
    }
}

/// Bir arama eşleşmesi: hangi klip, içerikteki UTF-16 konumu ve satır numarası (1'den başlar).
public struct ClipMatch: Equatable, Sendable {
    public let clipID: UUID
    public let location: Int
    public let line: Int
}

public enum ClipSearch {
    public static let maxMatches = 2_000

    public static func words(in query: String) -> [String] {
        query.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map(String.init)
    }

    /// Tüm kelimeleri (büyük/küçük harf duyarsız) içeren klipler, sıra korunur.
    public static func filter(_ items: [ClipItem], words: [String]) -> [ClipItem] {
        guard !words.isEmpty else { return items }
        return items.filter { item in
            let text = item.content as NSString
            return words.allSatisfy { text.range(of: $0, options: .caseInsensitive).location != NSNotFound }
        }
    }

    /// Filtrelenmiş kliplerdeki tüm eşleşmeler: önce klip sırası, sonra metin içindeki konum.
    public static func matches(in items: [ClipItem], words: [String]) -> [ClipMatch] {
        guard !words.isEmpty else { return [] }
        var result: [ClipMatch] = []
        for item in items {
            let text = item.content as NSString
            var locations: [Int] = []
            for word in words {
                var search = NSRange(location: 0, length: text.length)
                while search.length > 0 {
                    let found = text.range(of: word, options: .caseInsensitive, range: search)
                    if found.location == NSNotFound { break }
                    locations.append(found.location)
                    let next = found.location + max(found.length, 1)
                    search = NSRange(location: next, length: text.length - next)
                }
            }
            guard !locations.isEmpty else { continue }
            locations.sort()
            var line = 1
            var cursor = 0
            var previous = -1
            for location in locations where location != previous {
                previous = location
                while cursor < location {
                    if text.character(at: cursor) == 10 { line += 1 }
                    cursor += 1
                }
                result.append(ClipMatch(clipID: item.id, location: location, line: line))
                if result.count >= maxMatches { return result }
            }
        }
        return result
    }

    /// Tek satırlık önizleme. Eşleşme derindeyse metni ona göre kaydırır.
    public static func snippet(of content: String, around target: Int? = nil, words: [String] = [], maxLength: Int = 45) -> String {
        let text = content as NSString
        let length = text.length
        guard length > 0 else { return "" }

        var start0 = 0
        while start0 < length, isSpace(text.character(at: start0)) { start0 += 1 }
        var end0 = length
        while end0 > start0, isSpace(text.character(at: end0 - 1)) { end0 -= 1 }
        guard end0 > start0 else { return "" }

        var location = target
        if location == nil, !words.isEmpty {
            var best = NSNotFound
            for word in words {
                let found = text.range(of: word, options: .caseInsensitive)
                if found.location != NSNotFound, found.location < best { best = found.location }
            }
            if best != NSNotFound { location = best }
        }

        var start = start0
        if let location, location - start0 > 15 {
            start = max(start0, location - 12)
        }
        let end = min(end0, start + maxLength)
        let range = text.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: end - start))
        var piece = flatten(text.substring(with: range))
        if start > start0 { piece = "… " + piece }
        if NSMaxRange(range) < end0 { piece += " …" }
        return piece
    }

    /// Eşleşen aralıklar (sıralı, birleştirilmiş) — vurgulama için.
    public static func ranges(of words: [String], in string: String) -> [NSRange] {
        guard !words.isEmpty else { return [] }
        let text = string as NSString
        var ranges: [NSRange] = []
        for word in words {
            var search = NSRange(location: 0, length: text.length)
            while search.length > 0 {
                let found = text.range(of: word, options: .caseInsensitive, range: search)
                if found.location == NSNotFound || found.length == 0 { break }
                ranges.append(found)
                let next = NSMaxRange(found)
                search = NSRange(location: next, length: text.length - next)
            }
        }
        ranges.sort { $0.location < $1.location }
        var merged: [NSRange] = []
        for range in ranges {
            if let last = merged.last, range.location <= NSMaxRange(last) {
                merged[merged.count - 1] = NSUnionRange(last, range)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    private static func isSpace(_ c: unichar) -> Bool {
        c == 32 || c == 9 || c == 10 || c == 13
    }

    private static func flatten(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.utf16.count)
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\n", "\r", "\t": out.append(" ")
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}
