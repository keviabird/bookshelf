import Foundation

/// Массовое добавление книг на полку. Протокол позволяет подменять импорт в тестах ViewModel.
nonisolated protocol BookImporting: Sendable {
    /// При отмене задачи бросает `CancellationError`; уже сохранённые книги остаются на полке.
    /// - Parameter progress: вызывается не на главном потоке.
    func importBooks(
        _ books: [ImportedBook],
        progress: @Sendable (ImportProgress) -> Void
    ) async throws -> ImportSummary
}
