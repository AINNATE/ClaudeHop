import Foundation

enum LevelDBError: LocalizedError {
    case corrupt(String)

    var errorDescription: String? {
        switch self {
        case .corrupt(let detail): return "LevelDB: \(detail)"
        }
    }
}

// Đọc/ghi tối giản một thư mục LevelDB (đủ cho Local Storage của Chromium).
// - Đọc: quét mọi bảng .ldb và file .log, giữ bản có sequence lớn nhất cho mỗi key.
// - Ghi: nối một WriteBatch vào file .log hiện tại; LevelDB sẽ replay nó ở lần mở sau.
// Chỉ dùng khi không process nào đang mở database (Claude đã thoát).
struct LevelDB {
    let directory: URL

    private struct Entry {
        let sequence: UInt64
        let value: Data? // nil = đã xoá
    }

    // MARK: - Read

    func get(_ key: Data) throws -> Data? {
        try readAll()[key] ?? nil
    }

    func readAll() throws -> [Data: Data?] {
        var latest: [Data: Entry] = [:]
        func record(_ key: Data, _ entry: Entry) {
            if let existing = latest[key], existing.sequence > entry.sequence { return }
            latest[key] = entry
        }
        for file in try files(withExtension: "ldb") + files(withExtension: "sst") {
            try readTable(Data(contentsOf: file), into: record)
        }
        for file in try files(withExtension: "log") {
            for batch in Self.logRecords(try Data(contentsOf: file)) {
                try Self.parseBatch(batch) { key, sequence, value in record(key, Entry(sequence: sequence, value: value)) }
            }
        }
        return latest.mapValues { $0.value }
    }

    // MARK: - Write

    func put(_ values: [Data: Data]) throws {
        guard !values.isEmpty else { return }
        let manifest = try readManifest()
        var maxSequence = manifest.lastSequence
        for file in try files(withExtension: "log") {
            for batch in Self.logRecords(try Data(contentsOf: file)) where batch.count >= 12 {
                let sequence = batch.readUInt64LE(at: 0)
                let count = UInt64(batch.readUInt32LE(at: 8))
                maxSequence = max(maxSequence, sequence + count)
            }
        }
        for file in try files(withExtension: "ldb") + files(withExtension: "sst") {
            try readTable(Data(contentsOf: file)) { _, entry in maxSequence = max(maxSequence, entry.sequence) }
        }

        var batch = Data()
        batch.appendUInt64LE(maxSequence + 1)
        batch.appendUInt32LE(UInt32(values.count))
        for (key, value) in values.sorted(by: { $0.key.lexicographicallyPrecedes($1.key) }) {
            batch.append(1) // kTypeValue
            batch.appendVarint(UInt64(key.count))
            batch.append(key)
            batch.appendVarint(UInt64(value.count))
            batch.append(value)
        }

        // File log hiện tại: số lớn nhất và không nhỏ hơn log_number trong MANIFEST.
        let logs = try files(withExtension: "log").filter { (fileNumber($0) ?? 0) >= manifest.logNumber }
        let logURL = logs.max { (fileNumber($0) ?? 0) < (fileNumber($1) ?? 0) }
            ?? directory.appendingPathComponent(String(format: "%06llu.log", manifest.logNumber))
        let existing = (try? Data(contentsOf: logURL)) ?? Data()
        var output = existing
        Self.appendLogRecord(batch, to: &output)
        try output.write(to: logURL, options: .atomic)
    }

    // MARK: - Files

    private func files(withExtension ext: String) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == ext }
    }

    private func fileNumber(_ url: URL) -> UInt64? {
        UInt64(url.deletingPathExtension().lastPathComponent)
    }

    private struct Manifest {
        var logNumber: UInt64 = 0
        var lastSequence: UInt64 = 0
    }

    private func readManifest() throws -> Manifest {
        var manifest = Manifest()
        let currentURL = directory.appendingPathComponent("CURRENT")
        guard let name = try? String(contentsOf: currentURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, !name.contains("/")
        else { return manifest }
        let data = try Data(contentsOf: directory.appendingPathComponent(name))
        for edit in Self.logRecords(data) {
            var reader = ByteReader(edit)
            while !reader.isAtEnd {
                switch try reader.varint() {
                case 1: _ = try reader.lengthPrefixed()                       // comparator
                case 2: manifest.logNumber = try reader.varint()              // log number
                case 3: _ = try reader.varint()                               // next file
                case 4: manifest.lastSequence = max(manifest.lastSequence, try reader.varint())
                case 5: _ = try reader.varint(); _ = try reader.lengthPrefixed() // compact pointer
                case 6: _ = try reader.varint(); _ = try reader.varint()      // deleted file
                case 7:                                                       // new file
                    _ = try reader.varint(); _ = try reader.varint(); _ = try reader.varint()
                    _ = try reader.lengthPrefixed(); _ = try reader.lengthPrefixed()
                case 9: _ = try reader.varint()                               // prev log number
                default: throw LevelDBError.corrupt("unknown manifest tag")
                }
            }
        }
        return manifest
    }

    // MARK: - Log format (block 32 KiB, header: crc32c 4B, length 2B, type 1B)

    private static let blockSize = 32768
    private static let headerSize = 7

    static func logRecords(_ data: Data) -> [Data] {
        var records: [Data] = []
        var pending = Data()
        var offset = 0
        let bytes = [UInt8](data)
        while offset + headerSize <= bytes.count {
            let leftInBlock = blockSize - offset % blockSize
            if leftInBlock < headerSize { offset += leftInBlock; continue }
            let length = Int(bytes[offset + 4]) | Int(bytes[offset + 5]) << 8
            let type = bytes[offset + 6]
            let start = offset + headerSize
            guard type != 0, start + length <= bytes.count else { offset += leftInBlock; continue }
            let payload = Data(bytes[start..<start + length])
            switch type {
            case 1: records.append(payload); pending = Data()
            case 2: pending = payload
            case 3: pending.append(payload)
            case 4: pending.append(payload); records.append(pending); pending = Data()
            default: break
            }
            offset = start + length
        }
        return records
    }

    static func appendLogRecord(_ payload: Data, to output: inout Data) {
        var remaining = payload[...]
        var first = true
        repeat {
            let leftInBlock = blockSize - output.count % blockSize
            if leftInBlock < headerSize {
                output.append(Data(count: leftInBlock))
                continue
            }
            let available = leftInBlock - headerSize
            let fragment = remaining.prefix(available)
            remaining = remaining.dropFirst(fragment.count)
            let last = remaining.isEmpty
            let type: UInt8 = first && last ? 1 : first ? 2 : last ? 4 : 3
            var crcInput = Data([type])
            crcInput.append(fragment)
            output.appendUInt32LE(CRC32C.masked(crcInput))
            output.append(UInt8(fragment.count & 0xFF))
            output.append(UInt8(fragment.count >> 8))
            output.append(type)
            output.append(fragment)
            first = false
        } while !remaining.isEmpty
    }

    static func parseBatch(_ batch: Data, _ visit: (Data, UInt64, Data?) -> Void) throws {
        guard batch.count >= 12 else { return }
        let base = batch.readUInt64LE(at: 0)
        let count = Int(batch.readUInt32LE(at: 8))
        var reader = ByteReader(batch.subdata(in: 12..<batch.count))
        for index in 0..<count {
            let tag = try reader.byte()
            let key = try reader.lengthPrefixed()
            let value = tag == 1 ? try reader.lengthPrefixed() : nil
            visit(key, base + UInt64(index), value)
        }
    }

    // MARK: - Table format

    private func readTable(_ data: Data, into record: (Data, Entry) -> Void) throws {
        guard data.count >= 48 else { return }
        let footer = data.subdata(in: data.count - 48..<data.count)
        guard footer.readUInt64LE(at: 40) == 0xdb47_7524_8b80_fb57 else { return }
        var reader = ByteReader(footer)
        _ = try reader.varint(); _ = try reader.varint() // metaindex
        let indexOffset = Int(try reader.varint())
        let indexSize = Int(try reader.varint())
        let index = try Self.readBlock(data, offset: indexOffset, size: indexSize)
        for (_, handle) in try Self.blockEntries(index) {
            var handleReader = ByteReader(handle)
            let offset = Int(try handleReader.varint())
            let size = Int(try handleReader.varint())
            for (internalKey, value) in try Self.blockEntries(Self.readBlock(data, offset: offset, size: size)) {
                guard internalKey.count >= 8 else { continue }
                let trailer = internalKey.readUInt64LE(at: internalKey.count - 8)
                let key = internalKey.subdata(in: 0..<internalKey.count - 8)
                record(key, Entry(sequence: trailer >> 8, value: trailer & 0xFF == 1 ? value : nil))
            }
        }
    }

    private static func readBlock(_ data: Data, offset: Int, size: Int) throws -> Data {
        guard offset >= 0, offset + size + 5 <= data.count else { throw LevelDBError.corrupt("block out of range") }
        let raw = data.subdata(in: offset..<offset + size)
        switch data[data.startIndex + offset + size] {
        case 0: return raw
        case 1: return try Snappy.decompress(raw)
        default: throw LevelDBError.corrupt("unsupported compression")
        }
    }

    private static func blockEntries(_ block: Data) throws -> [(Data, Data)] {
        guard block.count >= 4 else { return [] }
        let restarts = Int(block.readUInt32LE(at: block.count - 4))
        let end = block.count - 4 - restarts * 4
        guard end >= 0 else { throw LevelDBError.corrupt("bad restart array") }
        var reader = ByteReader(block.subdata(in: 0..<end))
        var entries: [(Data, Data)] = []
        var lastKey = Data()
        while !reader.isAtEnd {
            let shared = Int(try reader.varint())
            let unshared = Int(try reader.varint())
            let valueLength = Int(try reader.varint())
            guard shared <= lastKey.count else { throw LevelDBError.corrupt("bad shared prefix") }
            var key = lastKey.prefix(shared)
            key.append(try reader.bytes(unshared))
            let value = try reader.bytes(valueLength)
            entries.append((Data(key), value))
            lastKey = Data(key)
        }
        return entries
    }
}

// MARK: - Helpers

struct ByteReader {
    private let bytes: [UInt8]
    private var position = 0

    init(_ data: Data) { bytes = [UInt8](data) }

    var isAtEnd: Bool { position >= bytes.count }

    mutating func byte() throws -> UInt8 {
        guard position < bytes.count else { throw LevelDBError.corrupt("unexpected end") }
        defer { position += 1 }
        return bytes[position]
    }

    mutating func varint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while shift < 64 {
            let b = try byte()
            result |= UInt64(b & 0x7F) << shift
            if b & 0x80 == 0 { return result }
            shift += 7
        }
        throw LevelDBError.corrupt("varint too long")
    }

    mutating func bytes(_ count: Int) throws -> Data {
        guard count >= 0, position + count <= bytes.count else { throw LevelDBError.corrupt("unexpected end") }
        defer { position += count }
        return Data(bytes[position..<position + count])
    }

    mutating func lengthPrefixed() throws -> Data {
        try bytes(Int(try varint()))
    }
}

extension Data {
    func readUInt32LE(at offset: Int) -> UInt32 {
        (0..<4).reduce(UInt32(0)) { $0 | UInt32(self[startIndex + offset + $1]) << (8 * UInt32($1)) }
    }

    func readUInt64LE(at offset: Int) -> UInt64 {
        (0..<8).reduce(UInt64(0)) { $0 | UInt64(self[startIndex + offset + $1]) << (8 * UInt64($1)) }
    }

    mutating func appendUInt32LE(_ value: UInt32) {
        for i in 0..<4 { append(UInt8((value >> (8 * UInt32(i))) & 0xFF)) }
    }

    mutating func appendUInt64LE(_ value: UInt64) {
        for i in 0..<8 { append(UInt8((value >> (8 * UInt64(i))) & 0xFF)) }
    }

    mutating func appendVarint(_ value: UInt64) {
        var v = value
        while v >= 0x80 {
            append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        append(UInt8(v))
    }
}

enum CRC32C {
    private static let table: [UInt32] = (0..<256).map { index -> UInt32 in
        var crc = UInt32(index)
        for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0x82F6_3B78 : crc >> 1 }
        return crc
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for b in data { crc = table[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFF_FFFF
    }

    static func masked(_ data: Data) -> UInt32 {
        let crc = checksum(data)
        return ((crc >> 15) | (crc << 17)) &+ 0xA282_EAD8
    }
}

enum Snappy {
    static func decompress(_ data: Data) throws -> Data {
        var reader = ByteReader(data)
        let length = Int(try reader.varint())
        var out = [UInt8]()
        out.reserveCapacity(length)
        while !reader.isAtEnd {
            let tag = try reader.byte()
            switch tag & 3 {
            case 0:
                var literal = Int(tag >> 2)
                if literal >= 60 {
                    let extra = literal - 59
                    literal = 0
                    for i in 0..<extra { literal |= Int(try reader.byte()) << (8 * i) }
                }
                out.append(contentsOf: try reader.bytes(literal + 1))
            case 1:
                let count = Int((tag >> 2) & 7) + 4
                let offset = Int(tag >> 5) << 8 | Int(try reader.byte())
                try copy(&out, offset: offset, count: count)
            case 2:
                let count = Int(tag >> 2) + 1
                let offset = Int(try reader.byte()) | Int(try reader.byte()) << 8
                try copy(&out, offset: offset, count: count)
            default:
                let count = Int(tag >> 2) + 1
                var offset = 0
                for i in 0..<4 { offset |= Int(try reader.byte()) << (8 * i) }
                try copy(&out, offset: offset, count: count)
            }
        }
        guard out.count == length else { throw LevelDBError.corrupt("snappy length mismatch") }
        return Data(out)
    }

    private static func copy(_ out: inout [UInt8], offset: Int, count: Int) throws {
        guard offset > 0, offset <= out.count else { throw LevelDBError.corrupt("snappy bad offset") }
        let start = out.count - offset
        for i in 0..<count { out.append(out[start + i]) }
    }
}
