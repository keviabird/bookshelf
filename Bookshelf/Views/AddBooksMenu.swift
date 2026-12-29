import SwiftUI

/// Кнопка панели «+»: добавить книгу вручную или импортировать библиотеку.
struct AddBooksMenu: View {
    let onAddBook: () -> Void
    let onImport: () -> Void

    var body: some View {
        Menu {
            Button(action: onAddBook) {
                Label("Добавить книгу", systemImage: "square.and.pencil")
            }
            .accessibilityIdentifier(AccessibilityID.Shelf.addBookItem)
            Button(action: onImport) {
                Label("Импорт из Goodreads", systemImage: "square.and.arrow.down")
            }
            .accessibilityIdentifier(AccessibilityID.Shelf.importItem)
        } label: {
            Label("Добавить книги", systemImage: "plus")
                .labelStyle(.iconOnly)
        }
        .accessibilityIdentifier(AccessibilityID.Shelf.addMenu)
    }
}

#Preview {
    AddBooksMenu(onAddBook: {}, onImport: {})
        .tint(Theme.Colors.accent)
}
