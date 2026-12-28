import Foundation
import Observation

/// Импорт одного файла: чтение, разбор, запись на полку.
@Observable
@MainActor
final class ImportViewModel: Identifiable {
    enum State: Equatable {
        /// Импорт ещё не начат или отменён.
        case idle
        case parsing
        case importing(ImportProgress)
        case finished(ImportSummary)
        case failed(String)
    }

    static let readErrorMessage = "Не удалось прочитать файл. Попробуйте выбрать его ещё раз."

    private(set) var state: State = .idle

    private let importer: BookImporting
    private let onFinish: () -> Void
    private var importTask: Task<Void, Never>?

    /// - Parameter onFinish: книги на полке могли измениться. Вызывается и после отмены или ошибки:
    ///   сохранённые до неё пачки остаются.
    init(importer: BookImporting, onFinish: @escaping () -> Void = {}) {
        self.importer = importer
        self.onFinish = onFinish
    }

    var isRunning: Bool {
        switch state {
        case .parsing, .importing: true
        case .idle, .finished, .failed: false
        }
    }

    /// - Parameter file: результат системного выбора файла.
    func start(_ file: Result<URL, any Error>) {
        guard !isRunning else { return }
        switch file {
        case .success(let url):
            state = .parsing
            importTask = Task { await run(url) }
        case .failure:
            state = .failed(Self.readErrorMessage)
        }
    }

    /// Экран вернётся в `idle`, когда импорт действительно остановится.
    func cancel() {
        importTask?.cancel()
    }

    /// Для тестов: дождаться окончания импорта.
    func waitForImport() async {
        await importTask?.value
    }

    private func run(_ url: URL) async {
        let parsed: GoodreadsParseResult
        do {
            parsed = try await Self.parseFile(at: url)
        } catch {
            state = Task.isCancelled ? .idle : .failed(Self.message(forFileError: error))
            return
        }
        guard !Task.isCancelled else {
            state = .idle
            return
        }
        guard !parsed.books.isEmpty || !parsed.skippedRows.isEmpty else {
            state = .failed("В файле нет книг.")
            return
        }

        do {
            var summary = try await importBooks(parsed.books)
            summary.skippedRows = parsed.skippedRows
            state = .finished(summary)
        } catch {
            // Отмену определяем по задаче, а не по типу ошибки — как в `BookSearchViewModel`.
            state = Task.isCancelled ? .idle : .failed("Не удалось импортировать книги. Попробуйте ещё раз.")
        }
        onFinish()
    }

    private func importBooks(_ books: [ImportedBook]) async throws -> ImportSummary {
        state = .importing(ImportProgress(processed: 0, total: books.count))
        // Импорт сообщает о ходе работы из фона. Поток с буфером в одно значение доставляет его сюда:
        // если экран не успевает, промежуточные значения пропускаются, а порядок сохраняется.
        let (updates, continuation) = AsyncStream.makeStream(
            of: ImportProgress.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let importer = importer
        async let summary = {
            defer { continuation.finish() }
            return try await importer.importBooks(books) { continuation.yield($0) }
        }()
        for await progress in updates {
            state = .importing(progress)
        }
        return try await summary
    }

    /// Файл лежит вне песочницы приложения: доступ к нему нужен только на время чтения.
    @concurrent
    nonisolated private static func parseFile(at url: URL) async throws -> GoodreadsParseResult {
        let isAccessing = url.startAccessingSecurityScopedResource()
        defer { if isAccessing { url.stopAccessingSecurityScopedResource() } }
        return try GoodreadsCSVParser.parse(Data(contentsOf: url))
    }

    static func message(forFileError error: any Error) -> String {
        switch error as? CSVImportError {
        case .notUTF8, .unterminatedQuote:
            "Файл повреждён или это не CSV. Скачайте экспорт из Goodreads ещё раз."
        case .missingColumns(let columns):
            "Это не похоже на экспорт Goodreads: нет колонок \(columns.joined(separator: ", "))."
        case nil:
            readErrorMessage
        }
    }
}
