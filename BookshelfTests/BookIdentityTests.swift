import Testing
@testable import Bookshelf

struct BookIdentityTests {
    @Test func keyJoinsNormalizedTitleAndAuthor() {
        #expect(BookIdentity.key(title: "  Братья   КАРАМАЗОВЫ ", author: "Фёдор Достоевский")
            == "братья карамазовы|федор достоевский")
    }

    @Test(arguments: [
        ("регистр", "ВОЙНА И МИР", "лев толстой"),
        ("пробелы по краям", "  Война и мир ", "\tЛев Толстой\n"),
        ("пробелы внутри", "Война  и\u{00A0}мир", "Лев \n Толстой")
    ])
    func sameBook(difference: String, title: String, author: String) {
        #expect(BookIdentity.key(title: title, author: author)
            == BookIdentity.key(title: "Война и мир", author: "Лев Толстой"), "\(difference)")
    }

    /// «ё» может прийти одним символом или как «е» + U+0308.
    @Test(arguments: ["Чёрный обелиск", "ЧЁРНЫЙ ОБЕЛИСК", "Че\u{0308}рный обелиск"])
    func yoEqualsYe(title: String) {
        #expect(BookIdentity.key(title: title, author: "") == BookIdentity.key(title: "Черный обелиск", author: ""))
    }

    /// Кроме «ё», диакритика значима: «й» и «и», «é» и «e» — разные буквы.
    @Test(arguments: [("Мой", "Мои"), ("Café", "Cafe")])
    func otherDiacriticsMatter(first: String, second: String) {
        #expect(BookIdentity.key(title: first, author: "") != BookIdentity.key(title: second, author: ""))
    }

    @Test func differentAuthorIsDifferentBook() {
        #expect(BookIdentity.key(title: "Мы", author: "Евгений Замятин") != BookIdentity.key(title: "Мы", author: ""))
    }
}
