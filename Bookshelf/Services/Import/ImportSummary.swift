import Foundation

/// Ход импорта: сколько книг файла уже обработано, включая дубли и несохранённые пачки.
nonisolated struct ImportProgress: Sendable, Equatable {
    let processed: Int
    let total: Int
}

/// Итог импорта.
nonisolated struct ImportSummary: Sendable, Equatable {
    var imported = 0
    /// Книги, которые уже есть на полке или повторяются в самом файле.
    var skippedDuplicates = 0
    /// Строки, пропущенные при разборе файла. `BookImporter` получает уже разобранные книги
    /// и оставляет список пустым — его заполняет тот, кто запускал разбор.
    var skippedRows: [SkippedRow] = []
    /// Пачки, которые не удалось сохранить: их книги на полку не попали.
    var failedBatches = 0
}
