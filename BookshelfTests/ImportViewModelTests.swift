import Foundation
import SwiftData
import Testing
@testable import Bookshelf

@MainActor
struct ImportViewModelTests {
    private struct ImportError: Error {}

    private let header = "Title,Author,Exclusive Shelf\n"

    /// Временный файл с содержимым; удаляется после `body`.
    private func withFile(_ content: String, _ body: (URL) async throws -> Void) async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).csv")
        try Data(content.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        try await body(url)
    }

    // MARK: - Успешный импорт

    @Test func goesThroughAllStates() async throws {
        let gate = Gate()
        let importer = FakeBookImporter { books, progress in
            progress(ImportProgress(processed: 1, total: books.count))
            await gate.wait()
            return ImportSummary(imported: 1, skippedDuplicates: 1)
        }
        var finishCount = 0
        let viewModel = ImportViewModel(importer: importer) { finishCount += 1 }
        #expect(viewModel.state == .idle)

        try await withFile(header + "Мы,Замятин,read\n,Без названия,read\nМы,Замятин,read\n") { url in
            viewModel.start(.success(url))
            #expect(viewModel.state == .parsing)
            #expect(viewModel.isRunning)

            let halfway = ImportViewModel.State.importing(ImportProgress(processed: 1, total: 2))
            while viewModel.state != halfway, viewModel.isRunning { await Task.yield() }
            #expect(viewModel.state == halfway)
            #expect(finishCount == 0)

            await gate.open()
            await viewModel.waitForImport()
        }

        // Пропуски при разборе файла добавлены к итогу импорта.
        #expect(viewModel.state == .finished(ImportSummary(
            imported: 1,
            skippedDuplicates: 1,
            skippedRows: [SkippedRow(row: 3, reason: .emptyTitle)]
        )))
        #expect(!viewModel.isRunning)
        #expect(finishCount == 1)
        #expect(await importer.calls.map { $0.map(\.title) } == [["Мы", "Мы"]])
    }

    @Test func secondStartIsIgnoredWhileRunning() async throws {
        let importer = FakeBookImporter()
        let viewModel = ImportViewModel(importer: importer)
        try await withFile(header + "Мы,Замятин,read\n") { url in
            viewModel.start(.success(url))
            viewModel.start(.success(url))
            await viewModel.waitForImport()
        }
        #expect(await importer.calls.count == 1)
    }

    // MARK: - Отмена

    /// Часть книг уже могла сохраниться, поэтому список перезагружается и после отмены.
    @Test func cancelDuringImportReturnsToIdleAndReloads() async throws {
        let importer = FakeBookImporter { _, _ in
            try await Task.sleep(for: .seconds(60))
            return ImportSummary()
        }
        var finishCount = 0
        let viewModel = ImportViewModel(importer: importer) { finishCount += 1 }
        try await withFile(header + "Мы,Замятин,read\n") { url in
            viewModel.start(.success(url))
            while viewModel.state == .parsing { await Task.yield() }
            viewModel.cancel()
            await viewModel.waitForImport()
        }
        #expect(viewModel.state == .idle)
        #expect(finishCount == 1)
    }

    @Test func cancelDuringParsingNeverStartsImport() async throws {
        let importer = FakeBookImporter()
        let viewModel = ImportViewModel(importer: importer)
        try await withFile(header + "Мы,Замятин,read\n") { url in
            viewModel.start(.success(url))
            viewModel.cancel()
            await viewModel.waitForImport()
        }
        #expect(viewModel.state == .idle)
        #expect(await importer.calls.isEmpty)
    }

    /// Отмена пришла, когда всё уже сохранено: показываем настоящий итог.
    @Test func cancelTooLateShowsSummary() async throws {
        let gate = Gate()
        let importer = FakeBookImporter { books, _ in
            await gate.wait() // на отмену не реагирует
            return ImportSummary(imported: books.count)
        }
        let viewModel = ImportViewModel(importer: importer)
        try await withFile(header + "Мы,Замятин,read\n") { url in
            viewModel.start(.success(url))
            while viewModel.state == .parsing { await Task.yield() }
            viewModel.cancel()
            await gate.open()
            await viewModel.waitForImport()
        }
        #expect(viewModel.state == .finished(ImportSummary(imported: 1)))
    }

    // MARK: - Ошибки

    @Test(arguments: [
        ("name,price\nx,1\n", "Это не похоже на экспорт Goodreads: нет колонок Title, Author, Exclusive Shelf."),
        ("Title,\"Author\nx", "Файл повреждён или это не CSV. Скачайте экспорт из Goodreads ещё раз."),
        ("Title,Author,Exclusive Shelf\n", "В файле нет книг.")
    ])
    func badFileShowsMessage(content: String, message: String) async throws {
        let importer = FakeBookImporter()
        let viewModel = ImportViewModel(importer: importer)
        try await withFile(content) { url in
            viewModel.start(.success(url))
            await viewModel.waitForImport()
        }
        #expect(viewModel.state == .failed(message))
        #expect(await importer.calls.isEmpty)
    }

    @Test func missingFileShowsReadError() async {
        let viewModel = ImportViewModel(importer: FakeBookImporter())
        viewModel.start(.success(URL(filePath: "/нет/такого.csv")))
        await viewModel.waitForImport()
        #expect(viewModel.state == .failed(ImportViewModel.readErrorMessage))
    }

    @Test func pickerErrorShowsReadError() {
        let viewModel = ImportViewModel(importer: FakeBookImporter())
        viewModel.start(.failure(ImportError()))
        #expect(viewModel.state == .failed(ImportViewModel.readErrorMessage))
    }

    @Test func importerErrorShowsMessage() async throws {
        let viewModel = ImportViewModel(importer: FakeBookImporter { _, _ in throw ImportError() })
        try await withFile(header + "Мы,Замятин,read\n") { url in
            viewModel.start(.success(url))
            await viewModel.waitForImport()
        }
        #expect(viewModel.state == .failed("Не удалось импортировать книги. Попробуйте ещё раз."))
    }

    // MARK: - Вместе со списком

    /// Настоящий импортёр и репозиторий: после импорта список показывает новые книги.
    @Test func bookListReloadsAfterImport() async throws {
        let store = try TestStore()
        let list = BookListViewModel(
            repository: store.repository,
            importer: BackgroundBookImporter(modelContainer: store.container),
            sortStorage: BookSortStorage(defaults: makeIsolatedDefaults())
        )
        list.loadBooks()
        #expect(list.books.isEmpty)

        try await withFile(header + "Мы,Замятин,read\nИдиот,Достоевский,to-read\n") { url in
            list.startImport(.success(url))
            await list.importViewModel?.waitForImport()
        }
        #expect(list.importViewModel?.state == .finished(ImportSummary(imported: 2)))
        #expect(Set(list.books.map(\.title)) == ["Мы", "Идиот"])
    }

    @Test(arguments: [
        ([5], "Строки в файле: 5"),
        ([1, 2, 3, 4, 5], "Строки в файле: 1, 2, 3, 4, 5"),
        ([1, 2, 3, 4, 5, 6, 7], "Строки в файле: 1, 2, 3, 4, 5 и ещё 2")
    ])
    func skippedRowsText(rows: [Int], text: String) {
        #expect(ImportSummaryView.rowsText(rows) == text)
    }
}
