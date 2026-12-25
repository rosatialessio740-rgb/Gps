import Compression
import Foundation

struct BundledVoicePack: Identifiable, Hashable {
    var id: String
    var title: String
    var subtitle: String

    static let all: [BundledVoicePack] = [
        BundledVoicePack(id: "isabella", title: "Isabella", subtitle: "Voce umana · Calda e rilassante"),
        BundledVoicePack(id: "elsa", title: "Elsa", subtitle: "Voce umana · Chiara stile Waze"),
        BundledVoicePack(id: "diego", title: "Diego", subtitle: "Voce umana · Maschile calda")
    ]
}

struct CustomVoicePack: Identifiable, Codable, Equatable, Hashable {
    var id: String
    var name: String
    var importedAt: Date
}

enum VoiceClipID {
    static let all: [String] = [
        "start", "arrived", "rerouting", "keep_straight", "turn_left", "turn_right",
        "slight_left", "slight_right", "sharp_left", "sharp_right", "keep_left", "keep_right",
        "uturn", "roundabout_1", "roundabout_2", "roundabout_3", "roundabout_4",
        "roundabout_generic", "exit_highway", "merge", "in_50m", "in_100m", "in_200m",
        "in_300m", "in_500m", "in_1km", "alert_speedcam", "alert_police", "alert_accident",
        "alert_roadwork", "alert_hazard", "alert_traffic", "preview"
    ]

    static let audioExtensions = ["mp3", "m4a", "wav", "aac", "caf"]
}

enum VoicePackStore {
    static let customPrefix = "custom:"

    static func isCustom(_ packId: String) -> Bool {
        packId.hasPrefix(customPrefix)
    }

    static func customRoot() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let root = base.appendingPathComponent("CustomVoicePacks", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    static func customDirectory(for packId: String) -> URL {
        let name = String(packId.dropFirst(customPrefix.count))
        return customRoot().appendingPathComponent(name, isDirectory: true)
    }

    static func clipURL(clipId: String, packId: String) -> URL? {
        if isCustom(packId), let custom = firstAudioFile(named: clipId, in: customDirectory(for: packId)) {
            return custom
        }
        if !isCustom(packId), let bundled = bundledClipURL(clipId: clipId, packId: packId) {
            return bundled
        }
        if packId != "isabella" {
            return bundledClipURL(clipId: clipId, packId: "isabella")
        }
        return nil
    }

    static func bundledClipURL(clipId: String, packId: String) -> URL? {
        let subdirectory = "VoicePacks/\(packId)"
        for ext in VoiceClipID.audioExtensions {
            if let url = Bundle.main.url(forResource: clipId, withExtension: ext, subdirectory: subdirectory) {
                return url
            }
        }
        if let resourceURL = Bundle.main.resourceURL {
            let folder = resourceURL.appendingPathComponent(subdirectory, isDirectory: true)
            if let url = firstAudioFile(named: clipId, in: folder) {
                return url
            }
        }
        return nil
    }

    static func firstAudioFile(named clipId: String, in directory: URL) -> URL? {
        for ext in VoiceClipID.audioExtensions {
            let url = directory.appendingPathComponent("\(clipId).\(ext)")
            if FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    static func importPack(from urls: [URL]) throws -> CustomVoicePack {
        guard let first = urls.first else {
            throw VoicePackImportError.emptySelection
        }
        let accessed = urls.map { ($0, $0.startAccessingSecurityScopedResource()) }
        defer {
            for (url, started) in accessed where started {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let packName = sanitizedName(from: first)
        let packId = customPrefix + packName
        let destination = customDirectory(for: packId)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        var copied = 0
        for url in urls {
            copied += try copyImportedItem(url, into: destination)
        }
        if copied == 0 {
            try? FileManager.default.removeItem(at: destination)
            throw VoicePackImportError.noAudioFound
        }
        return CustomVoicePack(id: packId, name: packName, importedAt: Date())
    }

    static func deleteCustomPack(_ pack: CustomVoicePack) {
        let directory = customDirectory(for: pack.id)
        try? FileManager.default.removeItem(at: directory)
    }

    private static func copyImportedItem(_ url: URL, into destination: URL) throws -> Int {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return 0
        }
        if isDirectory.boolValue {
            return try copyAudioFiles(from: url, into: destination)
        }
        let ext = url.pathExtension.lowercased()
        if ext == "zip" {
            let unpacked = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: unpacked) }
            try ZipUnpacker.unzip(url, to: unpacked)
            return try copyAudioFiles(from: unpacked, into: destination)
        }
        if VoiceClipID.audioExtensions.contains(ext) {
            let target = destination.appendingPathComponent(url.lastPathComponent)
            if FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.removeItem(at: target)
            }
            try FileManager.default.copyItem(at: url, to: target)
            return 1
        }
        return 0
    }

    private static func copyAudioFiles(from directory: URL, into destination: URL) throws -> Int {
        let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        var copied = 0
        while let item = enumerator?.nextObject() as? URL {
            let ext = item.pathExtension.lowercased()
            guard VoiceClipID.audioExtensions.contains(ext) else { continue }
            if item.path.contains("__MACOSX") { continue }
            let target = destination.appendingPathComponent(item.lastPathComponent)
            if FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.removeItem(at: target)
            }
            try FileManager.default.copyItem(at: item, to: target)
            copied += 1
        }
        return copied
    }

    private static func sanitizedName(from url: URL) -> String {
        let raw = url.deletingPathExtension().lastPathComponent
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let filtered = String(raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let collapsed = filtered.replacingOccurrences(of: " ", with: "-")
        return collapsed.isEmpty ? "pacchetto-\(Int(Date().timeIntervalSince1970))" : collapsed
    }
}

enum VoicePackImportError: LocalizedError {
    case emptySelection
    case noAudioFound
    case invalidZip

    var errorDescription: String? {
        switch self {
        case .emptySelection:
            return "Nessun file selezionato."
        case .noAudioFound:
            return "Nessun file audio trovato. Usa clip come turn_left.mp3, start.mp3, alert_speedcam.mp3."
        case .invalidZip:
            return "Impossibile aprire il file ZIP."
        }
    }
}

enum ZipUnpacker {
    static func unzip(_ zipURL: URL, to destination: URL) throws {
        let data = try Data(contentsOf: zipURL)
        var offset = 0
        var extracted = 0
        while offset + 30 <= data.count {
            let signature = readUInt32(data, offset)
            if signature == 0x02014b50 || signature == 0x06054b50 {
                break
            }
            guard signature == 0x04034b50 else {
                throw VoicePackImportError.invalidZip
            }
            let flags = readUInt16(data, offset + 6)
            let method = readUInt16(data, offset + 8)
            let compressedSize = Int(readUInt32(data, offset + 18))
            let uncompressedSize = Int(readUInt32(data, offset + 22))
            let nameLength = Int(readUInt16(data, offset + 26))
            let extraLength = Int(readUInt16(data, offset + 28))
            let nameStart = offset + 30
            let nameEnd = nameStart + nameLength
            guard nameEnd + extraLength <= data.count else { throw VoicePackImportError.invalidZip }
            let nameData = data.subdata(in: nameStart..<nameEnd)
            let name = String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .isoLatin1) ?? ""
            let payloadStart = nameEnd + extraLength
            let payloadSize = compressedSize
            if flags & 0x08 != 0 && compressedSize == 0 {
                throw VoicePackImportError.invalidZip
            }
            let payloadEnd = payloadStart + payloadSize
            guard payloadEnd <= data.count else { throw VoicePackImportError.invalidZip }
            if !name.isEmpty, !name.hasSuffix("/"), !name.contains("..") {
                let fileURL = destination.appendingPathComponent(name)
                try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                let payload = data.subdata(in: payloadStart..<payloadEnd)
                let output: Data
                if method == 0 {
                    output = payload
                } else if method == 8 {
                    output = try inflate(payload, expectedSize: max(uncompressedSize, payload.count * 4))
                } else {
                    throw VoicePackImportError.invalidZip
                }
                try output.write(to: fileURL)
                extracted += 1
            }
            offset = payloadEnd
            if flags & 0x08 != 0 {
                if offset + 4 <= data.count, readUInt32(data, offset) == 0x08074b50 {
                    offset += 16
                } else {
                    offset += 12
                }
            }
        }
        if extracted == 0 {
            throw VoicePackImportError.noAudioFound
        }
    }

    private static func inflate(_ data: Data, expectedSize: Int) throws -> Data {
        var capacity = max(expectedSize, 64 * 1024)
        while capacity <= 16 * 1024 * 1024 {
            var output = Data(count: capacity)
            let decoded: Int = output.withUnsafeMutableBytes { destBuffer in
                data.withUnsafeBytes { srcBuffer in
                    guard let dest = destBuffer.bindMemory(to: UInt8.self).baseAddress,
                          let src = srcBuffer.bindMemory(to: UInt8.self).baseAddress else {
                        return 0
                    }
                    return compression_decode_buffer(dest, capacity, src, data.count, nil, COMPRESSION_ZLIB)
                }
            }
            if decoded > 0 {
                output.count = decoded
                return output
            }
            capacity *= 2
        }
        throw VoicePackImportError.invalidZip
    }

    private static func readUInt16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
    }

    private static func readUInt32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset])
            | UInt32(data[offset + 1]) << 8
            | UInt32(data[offset + 2]) << 16
            | UInt32(data[offset + 3]) << 24
    }
}
