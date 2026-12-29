import SwiftUI

/// Sheet импорта из Goodreads: ход работы, отмена и итог.
struct ImportView: View {
    let viewModel: ImportViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Импорт из Goodreads")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if viewModel.isRunning {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Отмена") { viewModel.cancel() }
                                .accessibilityIdentifier(AccessibilityID.Import.cancelButton)
                        }
                    } else {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Готово") { dismiss() }
                                .accessibilityIdentifier(AccessibilityID.Import.doneButton)
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        // Смахнуть идущий импорт нельзя: он продолжился бы незаметно. Для остановки есть «Отмена».
        .interactiveDismissDisabled(viewModel.isRunning)
        .onChange(of: viewModel.state) { _, state in
            if state == .idle { dismiss() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .parsing:
            ProgressView("Читаем файл…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .importing(let progress):
            ImportProgressView(processed: progress.processed, total: progress.total)
        case .finished(let summary):
            ImportSummaryView(summary: summary)
        case .failed(let message):
            ContentUnavailableView {
                Label("Импорт не удался", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            }
            .accessibilityIdentifier(AccessibilityID.Import.error)
        }
    }
}
