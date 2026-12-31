import Compression
import Foundation

/// The zlib format (RFC 1950) around the system's raw deflate.
enum Zlib {
    enum Failure: Error { case damaged }
    /// Far more than any drawing. A small file must not fill the memory.
    static let largest = 48_000_000

    static func pack(_ data: Data) throws -> Data {
        var result = Data([0x78, 0x9C])
        let filter = try OutputFilter(.compress, using: .zlib) { if let part = $0 { result.append(part) } }
        try filter.write(data)
        try filter.finalize()
        withUnsafeBytes(of: adler32(data).bigEndian) { result.append(contentsOf: $0) }
        return result
    }

    static func unpack(_ file: Data) throws -> Data {
        let bytes = [UInt8](file)
        guard bytes.count > 6, bytes[0] & 15 == 8, (Int(bytes[0]) << 8 + Int(bytes[1])) % 31 == 0, bytes[1] & 32 == 0 else { throw Failure.damaged }
        var result = Data()
        let filter = try OutputFilter(.decompress, using: .zlib) { part in
            if let part { result.append(part) }
            if result.count > largest { throw Failure.damaged }
        }
        try filter.write(Data(bytes[2..<(bytes.count - 4)]))
        try filter.finalize()
        let expected = bytes.suffix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        guard adler32(result) == expected else { throw Failure.damaged }
        return result
    }

    private static func adler32(_ data: Data) -> UInt32 {
        var a: UInt32 = 1, b: UInt32 = 0
        data.withUnsafeBytes { bytes in
            var at = 0
            while at < bytes.count {
                // As many as fit before the sums could overflow.
                let end = min(at + 5552, bytes.count)
                while at < end { a &+= UInt32(bytes[at]); b &+= a; at += 1 }
                a %= 65521
                b %= 65521
            }
        }
        return b << 16 | a
    }
}
