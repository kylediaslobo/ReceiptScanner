import Foundation

/// Builds a .zip in memory with its entries stored uncompressed. An .xlsx is a zip of small XML
/// parts, so this is all the export needs and it keeps the app free of third-party code.
struct ZipWriter {
    private struct Entry {
        let name: [UInt8]
        let crc: UInt32
        let size: UInt32
        let offset: UInt32
    }

    private var bytes = Data()
    private var entries: [Entry] = []

    // Fixed timestamp (1 January 1980, the earliest a zip can hold), so the same form always gives the same file.
    private static let dosTime: UInt16 = 0
    private static let dosDate: UInt16 = 0x0021
    /// Bit 11: file names are UTF-8.
    private static let flags: UInt16 = 0x0800

    mutating func add(_ name: String, _ content: String) {
        add(name, Data(content.utf8))
    }

    mutating func add(_ name: String, _ content: Data) {
        let entry = Entry(name: Array(name.utf8), crc: CRC32.checksum(content), size: UInt32(content.count), offset: UInt32(bytes.count))
        entries.append(entry)

        // Local file header
        bytes.append(le: UInt32(0x04034B50))
        bytes.append(le: UInt16(20))               // version needed
        bytes.append(le: Self.flags)
        bytes.append(le: UInt16(0))                // method: stored
        bytes.append(le: Self.dosTime)
        bytes.append(le: Self.dosDate)
        bytes.append(le: entry.crc)
        bytes.append(le: entry.size)               // compressed size
        bytes.append(le: entry.size)               // uncompressed size
        bytes.append(le: UInt16(entry.name.count))
        bytes.append(le: UInt16(0))                // extra field length
        bytes.append(contentsOf: entry.name)
        bytes.append(content)
    }

    /// The finished archive: the entries, then the central directory that lists them.
    func finish() -> Data {
        var out = bytes
        let directoryOffset = UInt32(out.count)
        for entry in entries {
            out.append(le: UInt32(0x02014B50))
            out.append(le: UInt16(20))             // version made by
            out.append(le: UInt16(20))             // version needed
            out.append(le: Self.flags)
            out.append(le: UInt16(0))              // method: stored
            out.append(le: Self.dosTime)
            out.append(le: Self.dosDate)
            out.append(le: entry.crc)
            out.append(le: entry.size)
            out.append(le: entry.size)
            out.append(le: UInt16(entry.name.count))
            out.append(le: UInt16(0))              // extra field length
            out.append(le: UInt16(0))              // comment length
            out.append(le: UInt16(0))              // disk number
            out.append(le: UInt16(0))              // internal attributes
            out.append(le: UInt32(0))              // external attributes
            out.append(le: entry.offset)
            out.append(contentsOf: entry.name)
        }
        let directorySize = UInt32(out.count) - directoryOffset

        // End of central directory
        out.append(le: UInt32(0x06054B50))
        out.append(le: UInt16(0))                  // this disk
        out.append(le: UInt16(0))                  // disk with the directory
        out.append(le: UInt16(entries.count))
        out.append(le: UInt16(entries.count))
        out.append(le: directorySize)
        out.append(le: directoryOffset)
        out.append(le: UInt16(0))                  // comment length
        return out
    }
}

/// The checksum zip files use for each entry.
enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1
        }
        return value
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func append(le value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    mutating func append(le value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8(value >> 24))
    }
}
