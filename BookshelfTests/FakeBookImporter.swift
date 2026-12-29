import Foundation
@testable import Bookshelf

/// Импорт для тестов ViewModel: запоминает книги и отвечает через `handler`.
/// Соответствие протоколу — в расширении, как у `FakeBookSearchService`.
actor FakeBookImporter {
    typealias Handler = @Sendable (
        _ books: [ImportedBook],
        _ progress: @Sendable (ImportProgress) -> Void
    ) async throws -> ImportSummary

    private(set) var calls: [[ImportedBook]] = []
    private let handler: Handler

    init(_ handler: @escaping Handler = { books, _ in ImportSummary(imported: books.count) }) {
        self.handler = handler
    }

    func importBooks(
        _ books: [ImportedBook],
        progress: @Sendable (ImportProgress) -> Void
    ) async throws -> ImportSummary {
        calls.append(books)
        return try await handler(books, progress)
    }
}

extension FakeBookImporter: BookImporting {}
