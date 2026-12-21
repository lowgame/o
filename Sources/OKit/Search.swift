import Foundation

/// ⌘K araması için eşleştirme ve sıralama: büyük/küçük harf ve aksan duyarsız; ı/İ, i/I ile eşleşir
/// (Türkçe ve İngilizce klavyeden yazılan sorgular aynı sonucu verir).
public enum SearchRank {
    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    public static func terms(_ query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// nil: eşleşme yok. Küçük puan önde: 0 başlık bununla başlıyor, 1 başlıkta geçiyor, 2 yalnızca gövdede.
    /// Sorgudaki her kelime başlıkta ya da gövdede geçmelidir.
    public static func score(title: String, body: String, query: String) -> Int? {
        let words = terms(query)
        guard !words.isEmpty else { return nil }
        var inTitle = true
        for word in words {
            if contains(title, word) { continue }
            inTitle = false
            if !contains(body, word) { return nil }
        }
        guard inTitle else { return 2 }
        let full = words.joined(separator: " ")
        return fold(title).range(of: fold(full), options: options.union(.anchored)) != nil ? 0 : 1
    }

    /// Gövdede ilk eşleşmenin geçtiği satırdan, eşleşme ortada kalacak biçimde kısa bir parça.
    public static func snippet(_ body: String, query: String, width: Int = 64) -> String {
        let folded = fold(body)
        guard let word = terms(query).first(where: { contains(body, $0) }),
              let found = folded.range(of: fold(word), options: options) else {
            return firstLine(body, width: width)
        }
        // Katlama karakter sayısını değiştirmez: konum orijinal metne aynen taşınır.
        let lower = body.index(body.startIndex, offsetBy: folded.distance(from: folded.startIndex, to: found.lowerBound))
        let upper = body.index(lower, offsetBy: folded.distance(from: found.lowerBound, to: found.upperBound))
        let match = lower..<upper
        let lineStart = body[..<match.lowerBound].lastIndex(of: "\n").map { body.index(after: $0) } ?? body.startIndex
        let lineEnd = body[match.upperBound...].firstIndex(of: "\n") ?? body.endIndex
        let line = body[lineStart..<lineEnd]
        let before = line.distance(from: line.startIndex, to: match.lowerBound)
        guard line.count > width else { return String(line).trimmingCharacters(in: .whitespaces) }
        let lead = max(0, min(before - width / 3, line.count - width))
        let start = line.index(line.startIndex, offsetBy: lead)
        let end = line.index(start, offsetBy: width, limitedBy: line.endIndex) ?? line.endIndex
        var text = String(line[start..<end]).trimmingCharacters(in: .whitespaces)
        if start > line.startIndex { text = "…" + text }
        if end < line.endIndex { text += "…" }
        return text
    }

    public static func firstLine(_ text: String, width: Int = 64) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        return line.count > width ? String(line.prefix(width)) + "…" : line
    }

    static func contains(_ text: String, _ word: String) -> Bool {
        fold(text).range(of: fold(word), options: options) != nil
    }

    /// ı → i, İ → I (karakter sayısı aynı kalır).
    static func fold(_ text: String) -> String {
        guard text.contains(where: { $0 == "ı" || $0 == "İ" }) else { return text }
        return String(text.map { $0 == "ı" ? "i" : ($0 == "İ" ? "I" : $0) })
    }
}
