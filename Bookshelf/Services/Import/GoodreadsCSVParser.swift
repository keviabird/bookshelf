import Foundation

/// Разбор экспорта библиотеки Goodreads (My Books → Import and export → Export Library).
nonisolated enum GoodreadsCSVParser {
    private enum Column: String, CaseIterable {
        case title = "Title"
        case author = "Author"
        case shelf = "Exclusive Shelf"
        case isbn13 = "ISBN13"
        case pageCount = "Number of Pages"
        case yearPublished = "Year Published"
        case originalYear = "Original Publication Year"
        case dateAdded = "Date Added"

        static let required: [Column] = [.title, .author, .shelf]
    }

    /// - Parameter importDate: дата добавления для книг, у которых в файле её нет или она неверная.
    static func parse(_ data: Data, importDate: Date = .now) throws -> GoodreadsParseResult {
        let rows = try CSVReader.rows(in: data)
        let columns = try columnIndexes(header: rows.first ?? [])
        let dateFormatter = makeDateFormatter()

        var result = GoodreadsParseResult()
        for (index, row) in rows.enumerated().dropFirst() where row != [""] {
            func value(_ column: Column) -> String {
                guard let position = columns[column], row.indices.contains(position) else { return "" }
                return row[position].trimmingCharacters(in: .whitespacesAndNewlines)
            }

            let title = value(.title)
            guard !title.isEmpty else {
                result.skippedRows.append(SkippedRow(row: index + 1, reason: .emptyTitle))
                continue
            }
            result.books.append(ImportedBook(
                title: title,
                author: value(.author),
                status: status(shelf: value(.shelf)),
                pageCount: max(Int(value(.pageCount)) ?? 0, 0),
                publicationYear: Int(value(.originalYear)) ?? Int(value(.yearPublished)),
                dateAdded: dateFormatter.date(from: value(.dateAdded)) ?? importDate,
                isbn13: isbn(value(.isbn13))
            ))
        }
        return result
    }

    /// Колонки ищутся по названию: порядок в экспорте может измениться.
    private static func columnIndexes(header: [String]) throws -> [Column: Int] {
        var indexes: [Column: Int] = [:]
        for (index, name) in header.enumerated() {
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let column = Column(rawValue: name), indexes[column] == nil else { continue }
            indexes[column] = index
        }
        let missing = Column.required.filter { indexes[$0] == nil }
        guard missing.isEmpty else { throw CSVImportError.missingColumns(missing.map(\.rawValue)) }
        return indexes
    }

    private static func status(shelf: String) -> ReadingStatus {
        switch shelf {
        case "currently-reading": .reading
        case "read": .finished
        default: .wantToRead // "to-read" и собственные полки пользователя
        }
    }

    /// Goodreads пишет ISBN как формулу `="9780141036144"`, пустой — как `=""`.
    private static func isbn(_ value: String) -> String? {
        let isbn = value.trimmingCharacters(in: CharacterSet(charactersIn: "=\""))
        return isbn.isEmpty ? nil : isbn
    }

    private static func makeDateFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy/MM/dd"
        formatter.isLenient = false
        return formatter
    }
}
