import Foundation

/// Правило, по которому две книги считаются одной и той же, когда общего ключа Open Library нет.
/// Общее для поиска и импорта, чтобы дубли везде определялись одинаково.
nonisolated enum BookIdentity {
    /// Ключ для сравнения книг без учёта регистра, «ё» и лишних пробелов.
    static func key(title: String, author: String) -> String {
        "\(normalized(title))|\(normalized(author))"
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
