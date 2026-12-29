import Foundation
import Testing
@testable import Bookshelf

struct GoodreadsCSVParserTests {
    private final class BundleToken {}

    private let importDate = Date(timeIntervalSince1970: 1_800_000_000)

    /// Одна книга; поля, не заданные в тесте, — обычные значения.
    private func parseBook(_ fields: [String: String] = [:]) throws -> ImportedBook {
        let values = ["Title": "Dune", "Author": "Frank Herbert", "Exclusive Shelf": "to-read"]
            .merging(fields) { $1 }
        let columns = values.keys.sorted()
        let csv = columns.joined(separator: ",") + "\n" + columns.compactMap { values[$0] }.joined(separator: ",")
        let result = try GoodreadsCSVParser.parse(Data(csv.utf8), importDate: importDate)
        #expect(result.skippedRows.isEmpty)
        return try #require(result.books.first)
    }

    private func utcDate(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
    }

    // MARK: - Файл целиком

    @Test func parsesRealExportLayout() throws {
        let url = try #require(Bundle(for: BundleToken.self)
            .url(forResource: "goodreads_library_export", withExtension: "csv"))
        let result = try GoodreadsCSVParser.parse(Data(contentsOf: url), importDate: importDate)

        #expect(result.books == [
            ImportedBook(
                title: "1984", author: "George Orwell", status: .finished, pageCount: 328,
                publicationYear: 1949, dateAdded: try utcDate(2024, 1, 5), isbn13: "9780141036144"
            ),
            ImportedBook(
                title: "Dune (Dune, #1)", author: "Frank Herbert", status: .reading, pageCount: 0,
                publicationYear: 2019, dateAdded: try utcDate(2024, 3, 15), isbn13: nil
            ),
            ImportedBook(
                title: "Мастер и Маргарита", author: "Михаил Булгаков", status: .wantToRead, pageCount: 480,
                publicationYear: 1967, dateAdded: try utcDate(2023, 12, 31), isbn13: "9785170878895"
            )
        ])
        // Отзыв первой книги занимает две строки файла, но номер записи от этого не сдвигается.
        #expect(result.skippedRows == [SkippedRow(row: 5, reason: .emptyTitle)])
    }

    @Test func columnsAreFoundByName() throws {
        let csv = "\u{FEFF}Exclusive Shelf,Extra,Author,Title\r\nread,x,Лев Толстой,Война и мир\r\n"
        let book = try #require(try GoodreadsCSVParser.parse(Data(csv.utf8)).books.first)
        #expect(book.title == "Война и мир")
        #expect(book.author == "Лев Толстой")
        #expect(book.status == .finished)
    }

    @Test(arguments: [
        ("", ["Title", "Author", "Exclusive Shelf"]),
        ("Title,Author\nDune,Frank Herbert", ["Exclusive Shelf"]),
        ("name;price\nx;1", ["Title", "Author", "Exclusive Shelf"])
    ])
    func missingRequiredColumnsThrow(csv: String, missing: [String]) {
        #expect(throws: CSVImportError.missingColumns(missing)) {
            try GoodreadsCSVParser.parse(Data(csv.utf8))
        }
    }

    @Test func headerOnlyFileHasNoBooks() throws {
        let result = try GoodreadsCSVParser.parse(Data("Title,Author,Exclusive Shelf\n".utf8))
        #expect(result == GoodreadsParseResult())
    }

    @Test func emptyTitlesAreReportedAndBlankLinesIgnored() throws {
        let csv = "Title,Author,Exclusive Shelf\n,A,read\n\n  ,B,read\nМы,Замятин,read\n"
        let result = try GoodreadsCSVParser.parse(Data(csv.utf8))
        #expect(result.books.map(\.title) == ["Мы"])
        #expect(result.skippedRows == [
            SkippedRow(row: 2, reason: .emptyTitle),
            SkippedRow(row: 4, reason: .emptyTitle)
        ])
    }

    /// В строке меньше полей, чем в заголовке: недостающие считаются пустыми.
    @Test func shortRowIsPaddedWithDefaults() throws {
        let csv = "Title,Author,Exclusive Shelf,Number of Pages,Date Added\nМы"
        let book = try #require(try GoodreadsCSVParser.parse(Data(csv.utf8), importDate: importDate).books.first)
        #expect(book == ImportedBook(
            title: "Мы", author: "", status: .wantToRead, pageCount: 0,
            publicationYear: nil, dateAdded: importDate, isbn13: nil
        ))
    }

    // MARK: - Поля

    @Test(arguments: [
        ("to-read", ReadingStatus.wantToRead),
        ("currently-reading", .reading),
        ("read", .finished),
        ("did-not-finish", .wantToRead),
        ("", .wantToRead)
    ])
    func shelfToStatus(shelf: String, status: ReadingStatus) throws {
        #expect(try parseBook(["Exclusive Shelf": shelf]).status == status)
    }

    @Test(arguments: [
        ("=\"9780141036144\"", "9780141036144"),
        ("\"=\"\"9780141036144\"\"\"", "9780141036144"),
        ("9780141036144", "9780141036144"),
        ("=\"\"", nil),
        ("", nil)
    ] as [(String, String?)])
    func isbn(raw: String, expected: String?) throws {
        #expect(try parseBook(["ISBN13": raw]).isbn13 == expected)
    }

    @Test(arguments: [("412", 412), ("", 0), ("abc", 0), ("-5", 0)])
    func pageCount(raw: String, expected: Int) throws {
        #expect(try parseBook(["Number of Pages": raw]).pageCount == expected)
    }

    @Test(arguments: [
        (["Original Publication Year": "1965", "Year Published": "2019"], 1965),
        (["Original Publication Year": "", "Year Published": "2019"], 2019),
        (["Original Publication Year": "1965", "Year Published": ""], 1965),
        (["Original Publication Year": "", "Year Published": ""], nil)
    ] as [([String: String], Int?)])
    func publicationYear(fields: [String: String], expected: Int?) throws {
        let book = try parseBook(fields)
        #expect(book.publicationYear == expected)
    }

    @Test func dateAddedIsMidnightUTC() throws {
        #expect(try parseBook(["Date Added": "2024/02/29"]).dateAdded == utcDate(2024, 2, 29))
    }

    @Test(arguments: ["", "вчера", "2024/13/01", "2023/02/29", "05.01.2024"])
    func invalidDateBecomesImportDate(raw: String) throws {
        #expect(try parseBook(["Date Added": raw]).dateAdded == importDate)
    }
}
