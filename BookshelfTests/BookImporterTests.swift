import Foundation
import os
import SwiftData
import Testing
@testable import Bookshelf

/// Импорт в базу в памяти. Сохранённое проверяется через `persistedBooks()` — новый контекст.
@MainActor
struct BookImporterTests {
    private struct SaveError: Error {}

    private func imported(
        _ title: String,
        author: String = "Автор",
        status: ReadingStatus = .wantToRead,
        pageCount: Int = 0
    ) -> ImportedBook {
        ImportedBook(
            title: title, author: author, status: status, pageCount: pageCount,
            publicationYear: 1965, dateAdded: daysAgo(3), isbn13: nil
        )
    }

    private func numbered(_ range: ClosedRange<Int>) -> [ImportedBook] {
        range.map { imported("Книга \($0)") }
    }

    private func persistedTitles(_ store: TestStore) throws -> Set<String> {
        Set(try store.persistedBooks().map(\.title))
    }

    // MARK: - Что попадает на полку

    @Test func importsEveryBook() async throws {
        let store = try TestStore()
        let summary = try await BookImporter(modelContainer: store.container)
            .importBooks(numbered(1...7), batchSize: 3) { _ in }

        #expect(summary == ImportSummary(imported: 7))
        #expect(try persistedTitles(store) == Set((1...7).map { "Книга \($0)" }))
    }

    @Test func mapsFieldsThroughModelRules() async throws {
        let store = try TestStore()
        _ = try await BookImporter(modelContainer: store.container).importBooks([
            imported("Прочитана", status: .finished, pageCount: 300),
            imported("Читаю", status: .reading, pageCount: 200),
            imported("Без страниц", status: .finished)
        ]) { _ in }

        let books = Dictionary(uniqueKeysWithValues: try store.persistedBooks().map { ($0.title, $0) })
        let finished = try #require(books["Прочитана"])
        #expect(finished.status == .finished)
        #expect(finished.currentPage == 300)
        #expect(finished.author == "Автор")
        #expect(finished.publicationYear == 1965)
        #expect(finished.dateAdded == daysAgo(3))
        #expect(books["Читаю"]?.status == .reading)
        #expect(books["Читаю"]?.currentPage == nil)
        #expect(books["Без страниц"]?.status == .finished)
        #expect(books["Без страниц"]?.currentPage == nil)
    }

    @Test func skipsBooksOnShelfAndRepeatsInFile() async throws {
        let store = try TestStore()
        try store.repository.add(Book(title: "Чёрный обелиск", author: "Эрих Мария Ремарк", isFavorite: true))

        let summary = try await BookImporter(modelContainer: store.container).importBooks([
            imported("черный  обелиск", author: "Эрих Мария РЕМАРК"),
            imported("Мы"),
            imported("МЫ"), // повтор в той же пачке
            imported("Мы ") // повтор в следующей пачке
        ], batchSize: 3) { _ in }

        #expect(summary == ImportSummary(imported: 1, skippedDuplicates: 3))
        let books = try store.persistedBooks()
        #expect(books.count == 2)
        // Книга на полке осталась прежней.
        #expect(books.first { $0.title == "Чёрный обелиск" }?.isFavorite == true)
    }

    @Test func importingSameFileTwiceAddsNothing() async throws {
        let store = try TestStore()
        let importer = BookImporter(modelContainer: store.container)
        _ = try await importer.importBooks(numbered(1...5), batchSize: 2) { _ in }
        let second = try await importer.importBooks(numbered(1...5), batchSize: 2) { _ in }

        #expect(second == ImportSummary(skippedDuplicates: 5))
        #expect(try store.persistedBooks().count == 5)
    }

    // MARK: - Ход импорта

    @Test(arguments: [(0, [0]), (2, [0, 2]), (6, [0, 3, 6]), (7, [0, 3, 6, 7])])
    func progressGrowsToTotal(count: Int, processed: [Int]) async throws {
        let store = try TestStore()
        let log = OSAllocatedUnfairLock(initialState: [ImportProgress]())
        let books = (0..<count).map { imported("Книга \($0)") }
        _ = try await BookImporter(modelContainer: store.container).importBooks(books, batchSize: 3) { value in
            log.withLock { $0.append(value) }
        }
        #expect(log.withLock { $0 } == processed.map { ImportProgress(processed: $0, total: count) })
    }

    /// `progress` вызывается на акторе импорта, поэтому показывает, на каком потоке идёт работа.
    @Test func importerFromDependenciesWorksOffMainThread() async throws {
        let dependencies = AppDependencies.make(arguments: [AccessibilityID.LaunchArgument.uiTesting])
        let threads = OSAllocatedUnfairLock(initialState: [Bool]())
        var importer = dependencies.makeBookImporter()
        importer.batchSize = 1
        _ = try await importer.importBooks(numbered(1...2)) { _ in
            let isMain = Thread.isMainThread
            threads.withLock { $0.append(isMain) }
        }
        #expect(threads.withLock { $0 } == [false, false, false])
        #expect(try dependencies.container.mainContext.fetchCount(FetchDescriptor<Book>()) == 2)
    }

    // MARK: - Отмена и ошибки

    @Test func backgroundImporterStopsWhenCallerIsCancelled() async throws {
        let store = try TestStore()
        let importer = BackgroundBookImporter(modelContainer: store.container, batchSize: 2)
        let books = numbered(1...4)
        let task = Task {
            try await importer.importBooks(books) { _ in }
        }
        task.cancel() // задача ещё не началась: тест сам занимает главный актор
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try store.persistedBooks().isEmpty)
    }

    @Test func cancellationAfterFirstBatchKeepsOnlyThatBatch() async throws {
        let store = try TestStore()
        let books = numbered(1...9)
        let container = store.container
        let task = Task {
            try await BookImporter(modelContainer: container).importBooks(books, batchSize: 3) { value in
                // Отмена изнутри задачи: ровно после первой пачки, без гонки со временем.
                if value.processed == 3 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try persistedTitles(store) == ["Книга 1", "Книга 2", "Книга 3"])
    }

    @Test func failedSaveRollsBackOnlyItsBatch() async throws {
        let store = try TestStore()
        let attempts = OSAllocatedUnfairLock(initialState: 0)
        let importer = BookImporter(modelContainer: store.container) { context in
            let attempt = attempts.withLock { $0 += 1; return $0 }
            if attempt == 2 { throw SaveError() }
            try context.save()
        }
        // «Книга 3» из несохранённой пачки повторяется в третьей: там это уже не дубль.
        let books = numbered(1...4) + [imported("Книга 5"), imported("Книга 3")]
        let summary = try await importer.importBooks(books, batchSize: 2) { _ in }

        #expect(summary == ImportSummary(imported: 4, failedBatches: 1))
        #expect(try persistedTitles(store) == ["Книга 1", "Книга 2", "Книга 5", "Книга 3"])
        #expect(try store.persistedBooks().count == 4)
    }

    // MARK: - Главный контекст

    @Test func mainContextSeesImportedBooksAfterRefetch() async throws {
        let store = try TestStore()
        let repository = SwiftDataBookRepository(context: store.container.mainContext)
        try repository.add(Book(title: "Была раньше", author: "Автор"))
        #expect(try repository.fetchBooks().count == 1)

        _ = try await BookImporter(modelContainer: store.container).importBooks(numbered(1...3)) { _ in }

        #expect(Set(try repository.fetchBooks().map(\.title)) == ["Была раньше", "Книга 1", "Книга 2", "Книга 3"])
    }
}
