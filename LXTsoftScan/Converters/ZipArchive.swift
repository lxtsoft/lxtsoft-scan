import Foundation
import Compression

enum ZipError: LocalizedError {
    case invalidArchive
    case unsupportedCompression(Int)
    case inflateFailed

    var errorDescription: String? {
        switch self {
        case .invalidArchive: return "压缩包结构无效（不是有效的 DOCX/XLSX）。"
        case .unsupportedCompression(let method): return "不支持的压缩方式：\(method)"
        case .inflateFailed: return "解压失败，文件可能已损坏。"
        }
    }
}

/// 轻量 ZIP 读写实现：
/// - 读取：支持 Store(0) 与 Deflate(8)，使用系统 Compression 框架原生解压，无第三方依赖。
/// - 写入：使用 Store(0)，生成标准 ZIP，可供 Word / Excel / WPS 打开。
enum ZipCodec {

    // MARK: - 读取

    static func unzip(_ data: Data) throws -> [String: Data] {
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else { throw ZipError.invalidArchive }

        // 查找 EOCD（0x06054b50）
        let eocdSignature: [UInt8] = [0x50, 0x4B, 0x05, 0x06]
        var eocd = -1
        var i = bytes.count - 22
        while i >= 0 {
            if bytes[i] == eocdSignature[0], bytes[i + 1] == eocdSignature[1],
               bytes[i + 2] == eocdSignature[2], bytes[i + 3] == eocdSignature[3] {
                eocd = i
                break
            }
            i -= 1
        }
        guard eocd >= 0, eocd + 22 <= bytes.count else { throw ZipError.invalidArchive }

        let entryCount = Int(u16(bytes, eocd + 10))
        let centralOffset = Int(u32(bytes, eocd + 16))
        guard centralOffset >= 0, centralOffset < bytes.count else { throw ZipError.invalidArchive }

        var result: [String: Data] = [:]
        var p = centralOffset
        for _ in 0..<entryCount {
            guard p + 46 <= bytes.count, u32(bytes, p) == 0x02014B50 else { break }
            let method = Int(u16(bytes, p + 10))
            let compressedSize = Int(u32(bytes, p + 20))
            let uncompressedSize = Int(u32(bytes, p + 24))
            let nameLength = Int(u16(bytes, p + 28))
            let extraLength = Int(u16(bytes, p + 30))
            let commentLength = Int(u16(bytes, p + 32))
            let localOffset = Int(u32(bytes, p + 42))
            guard p + 46 + nameLength <= bytes.count else { throw ZipError.invalidArchive }
            let nameData = Data(bytes[(p + 46)..<(p + 46 + nameLength)])
            let name = String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .isoLatin1) ?? ""
            p += 46 + nameLength + extraLength + commentLength

            guard localOffset >= 0, localOffset + 30 <= bytes.count,
                  u32(bytes, localOffset) == 0x04034B50 else { continue }
            let localNameLength = Int(u16(bytes, localOffset + 26))
            let localExtraLength = Int(u16(bytes, localOffset + 28))
            let dataStart = localOffset + 30 + localNameLength + localExtraLength
            guard dataStart >= 0, compressedSize >= 0, dataStart + compressedSize <= bytes.count else { continue }
            let compressed = Data(bytes[dataStart..<(dataStart + compressedSize)])

            if name.hasSuffix("/") {
                continue
            }
            switch method {
            case 0:
                if compressed.count == uncompressedSize {
                    result[name] = compressed
                } else if uncompressedSize == 0 {
                    result[name] = Data()
                } else {
                    result[name] = compressed
                }
            case 8:
                let inflated = try inflate(compressed, expectedSize: uncompressedSize)
                result[name] = inflated
            default:
                continue
            }
        }
        guard !result.isEmpty else { throw ZipError.invalidArchive }
        return result
    }

    private static func u16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 1 < bytes.count else { return 0 }
        return UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func u32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 3 < bytes.count else { return 0 }
        return UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private static func inflate(_ source: Data, expectedSize: Int) throws -> Data {
        if expectedSize <= 0 {
            return Data()
        }
        var destination = Data(count: expectedSize)
        let written: Int = destination.withUnsafeMutableBytes { dstRaw in
            source.withUnsafeBytes { srcRaw in
                guard let dstPtr = dstRaw.bindMemory(to: UInt8.self).baseAddress,
                      let srcPtr = srcRaw.bindMemory(to: UInt8.self).baseAddress else {
                    return 0
                }
                return compression_decode_buffer(dstPtr,
                                                expectedSize,
                                                srcPtr,
                                                source.count,
                                                nil,
                                                COMPRESSION_ZLIB)
            }
        }
        if written == 0 {
            throw ZipError.inflateFailed
        }
        if written < expectedSize {
            return Data(destination.prefix(written))
        }
        return destination
    }

    // MARK: - 写入（Store 方式）

    static func zip(entries: [(name: String, data: Data)], to url: URL) throws {
        var archive = Data()
        var centralDirectory = Data()
        var offset: UInt32 = 0

        for entry in entries {
            let nameData = Data(entry.name.utf8)
            let payload = entry.data
            let crc = crc32(payload)
            let size = UInt32(payload.count)
            let nameLength = UInt16(nameData.count)

            let localHeaderOffset = offset
            var local = Data()
            local.appendUInt32(0x04034B50)
            local.appendUInt16(20)          // version needed
            local.appendUInt16(0x0800)      // UTF-8 flag
            local.appendUInt16(0)           // method: store
            local.appendUInt16(0)           // mod time
            local.appendUInt16(0x0021)      // mod date 1980-01-01
            local.appendUInt32(crc)
            local.appendUInt32(size)
            local.appendUInt32(size)
            local.appendUInt16(nameLength)
            local.appendUInt16(0)           // extra length
            local.append(nameData)
            local.append(payload)

            archive.append(local)
            offset += UInt32(local.count)

            var central = Data()
            central.appendUInt32(0x02014B50)
            central.appendUInt16(20)        // version made by
            central.appendUInt16(20)        // version needed
            central.appendUInt16(0x0800)
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt16(0x0021)
            central.appendUInt32(crc)
            central.appendUInt32(size)
            central.appendUInt32(size)
            central.appendUInt16(nameLength)
            central.appendUInt16(0)
            central.appendUInt16(0)
            central.appendUInt16(0)         // disk number start
            central.appendUInt16(0)         // internal attrs
            central.appendUInt32(0)         // external attrs
            central.appendUInt32(localHeaderOffset)
            central.append(nameData)
            centralDirectory.append(central)
        }

        let centralOffset = offset
        let centralSize = UInt32(centralDirectory.count)
        let count = UInt16(entries.count)
        archive.append(centralDirectory)

        var eocd = Data()
        eocd.appendUInt32(0x06054B50)
        eocd.appendUInt16(0)
        eocd.appendUInt16(0)
        eocd.appendUInt16(count)
        eocd.appendUInt16(count)
        eocd.appendUInt32(centralSize)
        eocd.appendUInt32(centralOffset)
        eocd.appendUInt16(0)
        archive.append(eocd)

        try archive.write(to: url, options: .atomic)
    }

    // MARK: - CRC32

    private static let crcTable: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            table[i] = c
        }
        return table
    }()

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let index = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[index] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}

private extension Data {
    mutating func appendUInt16(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }

    mutating func appendUInt32(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
