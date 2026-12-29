import SwiftUI

/// Ход импорта: полоса и «150 из 312».
struct ImportProgressView: View {
    let processed: Int
    let total: Int

    private var fraction: Double { total > 0 ? Double(processed) / Double(total) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Добавляем книги")
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                Text(ReadingFormat.percent(fraction))
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.accent)
            }
            .font(Theme.Fonts.sectionTitle)

            ProgressView(value: fraction)
                .progressViewStyle(ShelfProgressViewStyle(fill: Theme.Colors.accent))

            Text("\(processed) из \(total)")
                .font(Theme.Fonts.body)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Добавляем книги")
        .accessibilityValue("\(processed) из \(total)")
        .accessibilityIdentifier(AccessibilityID.Import.progress)
    }
}

#Preview {
    ImportProgressView(processed: 150, total: 312)
}
