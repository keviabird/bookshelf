import Foundation
import Testing
@testable import Bookshelf

struct CSVReaderTests {
    @Test(arguments: [
        ("a,b\nc,d", [["a", "b"], ["c", "d"]]),
        ("a,b\r\nc,d\r\n", [["a", "b"], ["c", "d"]]),
        ("a,,\n", [["a", "", ""]]),
        ("\"a,b\",c", [["a,b", "c"]]),
        ("\"a\nb\",\"c\r\nd\"", [["a\nb", "c\r\nd"]]),
        ("\"say \"\"hi\"\"\",b", [["say \"hi\"", "b"]]),
        ("\"\",\"\"", [["", ""]]),
        ("=\"978\",b", [["=\"978\"", "b"]]),
        ("a\n\nb", [["a"], [""], ["b"]]),
        ("Ёж,«🦔»", [["Ёж", "«🦔»"]]),
        ("\u{FEFF}a,b", [["a", "b"]]),
        ("\u{FEFF}\"a,b\"", [["a,b"]]),
        ("", [])
    ])
    func reads(csv: String, expected: [[String]]) throws {
        #expect(try CSVReader.rows(in: Data(csv.utf8)) == expected)
    }

    @Test func unterminatedQuoteThrows() {
        #expect(throws: CSVImportError.unterminatedQuote) {
            try CSVReader.rows(in: Data("a,\"b\nc,d".utf8))
        }
    }

    @Test func nonUTF8Throws() {
        #expect(throws: CSVImportError.notUTF8) {
            try CSVReader.rows(in: Data([0x61, 0xFF, 0xFE]))
        }
    }
}
