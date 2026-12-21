import CoreGraphics
import Foundation

/// writo'da kendi satırında duran bir Markdown resmi: `![açıklama](images/ad.png "width=50%")`.
/// Genişlik, standart Markdown başlığında saklanır: diğer uygulamalarda en fazla ipucu olarak görünür.
public struct MarkdownImage: Equatable, Sendable {
    /// Satırın (satır sonu hariç) metin içindeki aralığı.
    public let range: NSRange
    public let alt: String
    public let path: String
    /// Sütun genişliğinin yüzdesi; nil = sığdır (doğal boyut, sütundan geniş değil).
    public let widthPercent: Int?

    public init(range: NSRange, alt: String, path: String, widthPercent: Int?) {
        self.range = range
        self.alt = alt
        self.path = path
        self.widthPercent = widthPercent
    }

    /// Sürüklerken yapışılan genişlikler.
    public static let snapPercents = [25, 33, 50, 66, 75, 100]

    private static let pattern = try! NSRegularExpression(
        pattern: #"^[ \t]*!\[([^\]\n]*)\]\([ \t]*(<[^>\n]+>|[^\s)\n]+)(?:[ \t]+"([^"\n]*)")?[ \t]*\)[ \t]*$"#,
        options: [.anchorsMatchLines]
    )

    /// Metindeki resim satırları. Yalnızca resim içeren satırlar sayılır (satır içi resimler metin kalır).
    public static func scan(_ text: NSString) -> [MarkdownImage] {
        guard text.range(of: "![").location != NSNotFound else { return [] }
        return pattern.matches(in: text as String, range: NSRange(location: 0, length: text.length)).map { match in
            let alt = text.substring(with: match.range(at: 1))
            var path = text.substring(with: match.range(at: 2))
            if path.hasPrefix("<"), path.hasSuffix(">") { path = String(path.dropFirst().dropLast()) }
            let title = match.range(at: 3).location == NSNotFound ? "" : text.substring(with: match.range(at: 3))
            return MarkdownImage(range: match.range, alt: alt, path: path, widthPercent: width(fromTitle: title))
        }
    }

    static func width(fromTitle title: String) -> Int? {
        guard let range = title.range(of: #"width\s*=\s*(\d{1,3})\s*%"#, options: .regularExpression) else { return nil }
        let digits = title[range].filter(\.isNumber)
        guard let value = Int(digits), value > 0 else { return nil }
        return min(value, 100)
    }

    /// Bu resmin Markdown satırı (satır sonu olmadan).
    public static func markdown(alt: String, path: String, widthPercent: Int?) -> String {
        let target = path.contains(where: \.isWhitespace) ? "<\(path)>" : path
        let title = widthPercent.map { " \"width=\($0)%\"" } ?? ""
        return "![\(alt)](\(target)\(title))"
    }

    /// Ekranda kaplayacağı boyut (pt). Sığdır modunda hiçbir zaman büyütülmez ve `maxHeight`'ı aşmaz (uzun
    /// fotoğraf kaydırmadan bütün görünür); yüzde seçildiyse tam o genişlik.
    public static func displaySize(natural: CGSize, column: CGFloat, widthPercent: Int?, maxHeight: CGFloat = .greatestFiniteMagnitude) -> CGSize {
        guard natural.width > 0, natural.height > 0, column > 0 else { return CGSize(width: max(column, 1), height: 0) }
        var width: CGFloat
        if let widthPercent {
            width = column * CGFloat(widthPercent) / 100
        } else {
            width = min(natural.width, column)
            if width * natural.height / natural.width > maxHeight {
                width = max(40, maxHeight * natural.width / natural.height)
            }
        }
        let rounded = width.rounded()
        return CGSize(width: rounded, height: (rounded * natural.height / natural.width).rounded())
    }

    /// Sürükleme sırasında: verilen genişliğe en yakın yüzde; sığdır genişliğine yakınsa nil.
    public static func snap(width: CGFloat, column: CGFloat, fitWidth: CGFloat, tolerance: CGFloat = 14) -> Int? {
        if abs(width - fitWidth) <= tolerance { return nil }
        let nearest = snapPercents.min { abs(column * CGFloat($0) / 100 - width) < abs(column * CGFloat($1) / 100 - width) } ?? 100
        return nearest
    }

    /// images/20261221-114503-a1b2.png
    public static func newFilename(ext: String, date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let suffix = String(UUID().uuidString.prefix(4)).lowercased()
        let clean = ext.lowercased().filter { $0.isLetter || $0.isNumber }
        return "\(formatter.string(from: date))-\(suffix).\(clean.isEmpty ? "png" : clean)"
    }
}
