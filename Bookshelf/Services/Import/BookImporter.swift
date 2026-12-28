import Foundation
import SwiftData

/// Массовое добавление книг в фоне, на своём `ModelContext`.
/// Единственный путь записи помимо `BookRepository` (см. CLAUDE.md).
/// Приложение использует его через `BackgroundBookImporter`: сам по себе актор фон не гарантирует.
@ModelActor
actor BookImporter {
    /// `var` только ради значения по умолчанию для `init(modelContainer:)`, который создаёт макрос.
    private var save: @Sendable (ModelContext) throws -> Void = { try $0.save() }

    /// - Parameter save: сохранение контекста. Подменяется только в тестах, чтобы проверить откат.
    init(modelContainer: ModelContainer, save: @escaping @Sendable (ModelContext) throws -> Void) {
        self.modelContainer = modelContainer
        self.modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
        self.save = save
    }

    /// Добавляет книги пачками, каждая сохраняется отдельно. Ошибка сохранения отменяет только свою пачку.
    /// При отмене задачи бросает `CancellationError`; уже сохранённые пачки остаются на полке.
    /// - Parameter progress: вызывается не на главном потоке: в начале и после каждой пачки.
    func importBooks(
        _ books: [ImportedBook],
        batchSize: Int = 50,
        progress: @Sendable (ImportProgress) -> Void
    ) async throws -> ImportSummary {
        precondition(batchSize > 0, "Размер пачки должен быть положительным")
        // Недописанная пачка не должна сохраниться сама.
        modelContext.autosaveEnabled = false

        var summary = ImportSummary()
        var knownKeys = try existingKeys()
        progress(ImportProgress(processed: 0, total: books.count))

        for start in stride(from: 0, to: books.count, by: batchSize) {
            try Task.checkCancellation()
            let end = min(start + batchSize, books.count)
            importBatch(books[start..<end], knownKeys: &knownKeys, summary: &summary)
            progress(ImportProgress(processed: end, total: books.count))
        }
        return summary
    }

    private func importBatch(_ batch: ArraySlice<ImportedBook>, knownKeys: inout Set<String>, summary: inout ImportSummary) {
        var batchKeys: Set<String> = []
        for book in batch {
            let key = BookIdentity.key(title: book.title, author: book.author)
            guard !knownKeys.contains(key), batchKeys.insert(key).inserted else {
                summary.skippedDuplicates += 1
                continue
            }
            modelContext.insert(Self.makeBook(from: book))
        }
        guard !batchKeys.isEmpty else { return }

        do {
            try save(modelContext)
            // Ключи запоминаются только после сохранения: если пачка не записалась,
            // повтор той же книги дальше в файле — не дубль.
            knownKeys.formUnion(batchKeys)
            summary.imported += batchKeys.count
        } catch {
            modelContext.rollback()
            summary.failedBatches += 1
        }
    }

    private func existingKeys() throws -> Set<String> {
        let books = try modelContext.fetch(FetchDescriptor<Book>())
        return Set(books.map { BookIdentity.key(title: $0.title, author: $0.author) })
    }

    /// Статус и страницу согласует сам `Book`: его `init` вызывает `setStatus` / `setCurrentPage`.
    private static func makeBook(from imported: ImportedBook) -> Book {
        Book(
            title: imported.title,
            author: imported.author,
            status: imported.status,
            pageCount: imported.pageCount,
            publicationYear: imported.publicationYear,
            dateAdded: imported.dateAdded
        )
    }
}

/// Запускает `BookImporter` гарантированно вне главного потока.
///
/// `@ModelActor` не всегда уходит с главного потока: на iOS 17 он работает там, где создан,
/// а на iOS 27 — там, откуда вызван. Поэтому здесь в фоне происходит и то и другое.
nonisolated struct BackgroundBookImporter: Sendable {
    let modelContainer: ModelContainer

    /// См. `BookImporter.importBooks`. Отмена вызывающей задачи отменяет и импорт.
    @concurrent
    func importBooks(
        _ books: [ImportedBook],
        batchSize: Int = 50,
        progress: @Sendable (ImportProgress) -> Void
    ) async throws -> ImportSummary {
        try await BookImporter(modelContainer: modelContainer)
            .importBooks(books, batchSize: batchSize, progress: progress)
    }
}
