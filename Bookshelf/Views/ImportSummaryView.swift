import SwiftUI

/// Итог импорта. Нулевые строки, кроме «Добавлено», не показываются.
struct ImportSummaryView: View {
    let summary: ImportSummary

    var body: some View {
        Form {
            Section {
                LabeledContent("Добавлено", value: summary.imported, format: .number)
                    .accessibilityIdentifier(AccessibilityID.Import.importedCount)
                if summary.skippedDuplicates > 0 {
                    LabeledContent("Уже были на полке или повторялись", value: summary.skippedDuplicates, format: .number)
                }
                if !summary.skippedRows.isEmpty {
                    LabeledContent("Пропущено без названия", value: summary.skippedRows.count, format: .number)
                }
            } footer: {
                if !summary.skippedRows.isEmpty {
                    Text(Self.rowsText(summary.skippedRows.map(\.row)))
                }
            }

            if summary.failedBatches > 0 {
                Section {
                    Text("Часть книг не удалось сохранить. Импортируйте файл ещё раз: уже добавленные книги не повторятся.")
                        .foregroundStyle(.red)
                }
            }
        }
    }

    /// «Строки в файле: 5, 8 и ещё 3» — чтобы их можно было найти в таблице.
    static func rowsText(_ rows: [Int], limit: Int = 5) -> String {
        let shown = rows.prefix(limit).map(String.init).joined(separator: ", ")
        let rest = rows.count - limit
        return "Строки в файле: \(shown)" + (rest > 0 ? " и ещё \(rest)" : "")
    }
}

#Preview("Всё добавлено") {
    ImportSummaryView(summary: ImportSummary(imported: 312))
}

#Preview("С пропусками и ошибкой") {
    ImportSummaryView(summary: ImportSummary(
        imported: 212,
        skippedDuplicates: 47,
        skippedRows: (5...12).map { SkippedRow(row: $0, reason: .emptyTitle) },
        failedBatches: 1
    ))
}
