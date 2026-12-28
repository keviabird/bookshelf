import Foundation

/// Книга из файла импорта. Значение, а не модель SwiftData: его можно передавать между акторами.
nonisolated struct ImportedBook: Sendable, Equatable {
    var title: String
    var author: String
    var status: ReadingStatus
    /// Число страниц; 0 — неизвестно, как в `Book`.
    var pageCount: Int
    var publicationYear: Int?
    var dateAdded: Date
    var isbn13: String?
}

/// Строка файла, которую не удалось превратить в книгу.
nonisolated struct SkippedRow: Sendable, Equatable {
    enum Reason: Sendable, Equatable {
        case emptyTitle
    }

    /// Номер записи, как в Numbers или Excel: заголовок — 1, первая книга — 2.
    /// Перенос строки внутри поля номер не увеличивает.
    let row: Int
    let reason: Reason
}

nonisolated struct GoodreadsParseResult: Sendable, Equatable {
    var books: [ImportedBook] = []
    var skippedRows: [SkippedRow] = []
}

/// Файл целиком не подходит для импорта.
nonisolated enum CSVImportError: Error, Equatable {
    case notUTF8
    /// Кавычка не закрыта до конца файла: файл обрезан или повреждён.
    case unterminatedQuote
    /// Нет обязательных колонок — скорее всего, это не экспорт Goodreads.
    case missingColumns([String])
}
