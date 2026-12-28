import Foundation

/// Чтение CSV по RFC 4180: поля в кавычках, `""` внутри них, запятые и переносы строк в полях,
/// окончания строк `\n` и `\r\n`, UTF-8 BOM в начале.
///
/// Разбирает байты, а не `Character`: в Swift `\r\n` — один символ, а все служебные знаки CSV
/// однобайтовые и внутри многобайтовых символов UTF-8 не встречаются.
nonisolated struct CSVReader {
    private static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
    private static let quote = UInt8(ascii: "\"")
    private static let comma = UInt8(ascii: ",")
    private static let lineFeed = UInt8(ascii: "\n")
    private static let carriageReturn = UInt8(ascii: "\r")

    private var rows: [[String]] = []
    private var row: [String] = []
    private var field: [UInt8] = []
    private var isInsideQuotes = false
    /// Поле началось с кавычки: отличает `""` от отсутствующего поля и не даёт открыть кавычки дважды.
    private var isQuotedField = false

    /// Все записи файла, включая заголовок. Пустая строка файла — запись с одним пустым полем.
    static func rows(in data: Data) throws -> [[String]] {
        guard String(data: data, encoding: .utf8) != nil else { throw CSVImportError.notUTF8 }
        var bytes = [UInt8](data)[...]
        if bytes.starts(with: byteOrderMark) { bytes = bytes.dropFirst(byteOrderMark.count) }

        var reader = CSVReader()
        var index = bytes.startIndex
        while index < bytes.endIndex {
            let next = index + 1 < bytes.endIndex ? bytes[index + 1] : nil
            index += reader.consume(bytes[index], next: next)
        }
        return try reader.finish()
    }

    /// Обрабатывает байт и возвращает, на сколько байтов сдвинуться.
    private mutating func consume(_ byte: UInt8, next: UInt8?) -> Int {
        if isInsideQuotes { return consumeQuoted(byte, next: next) }
        switch byte {
        case Self.quote where field.isEmpty && !isQuotedField:
            isInsideQuotes = true
            isQuotedField = true
        case Self.comma:
            endField()
        case Self.lineFeed:
            endRow()
        case Self.carriageReturn where next == Self.lineFeed:
            endRow()
            return 2
        default:
            field.append(byte)
        }
        return 1
    }

    private mutating func consumeQuoted(_ byte: UInt8, next: UInt8?) -> Int {
        guard byte == Self.quote else {
            field.append(byte)
            return 1
        }
        guard next == Self.quote else {
            isInsideQuotes = false
            return 1
        }
        field.append(Self.quote)
        return 2
    }

    private mutating func endField() {
        // Весь файл уже проверен на UTF-8, а границы полей не разрывают символы: `nil` здесь не бывает.
        row.append(String(bytes: field, encoding: .utf8) ?? "")
        field.removeAll(keepingCapacity: true)
        isQuotedField = false
    }

    private mutating func endRow() {
        endField()
        rows.append(row)
        row.removeAll(keepingCapacity: true)
    }

    private mutating func finish() throws -> [[String]] {
        guard !isInsideQuotes else { throw CSVImportError.unterminatedQuote }
        // Последняя строка может не заканчиваться переносом.
        if !field.isEmpty || !row.isEmpty || isQuotedField { endRow() }
        return rows
    }
}
