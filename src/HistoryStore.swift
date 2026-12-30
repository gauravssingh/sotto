import Foundation

struct TranscriptRecord: Identifiable, Codable, Equatable {
    enum Source: String, Codable {
        case dictation
        case file
    }

    let id: UUID
    let title: String
    let source: Source
    let language: String
    let modelPackID: String
    let createdAt: Date
    let durationSeconds: Double
    let text: String
    let filePath: String?
    let words: [ASRWord]

    var wordCount: Int {
        text.split { $0.isWhitespace || $0.isNewline }.count
    }

    var formattedDuration: String {
        let s = max(0, Int(durationSeconds.rounded()))
        if s >= 3600 {
            return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        }
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

final class HistoryStore: ObservableObject {
    @Published private(set) var records: [TranscriptRecord] = []

    let storageURL: URL
    private let maxRecords = 200
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = appSupport.appendingPathComponent("Sotto", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.storageURL = dir.appendingPathComponent("history.json")
        }
        load()
    }

    func load() {
        guard FileManager.default.fileExists(atPath: storageURL.path),
              let data = try? Data(contentsOf: storageURL),
              let decoded = try? decoder.decode([TranscriptRecord].self, from: data) else {
            records = []
            return
        }
        records = decoded.sorted { $0.createdAt > $1.createdAt }
    }

    func add(_ record: TranscriptRecord) {
        let trimmed = record.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        records.insert(record, at: 0)
        if records.count > maxRecords {
            records = Array(records.prefix(maxRecords))
        }
        save()
    }

    func updateText(id: UUID, text: String) {
        guard let idx = records.firstIndex(where: { $0.id == id }) else { return }
        let old = records[idx]
        records[idx] = TranscriptRecord(
            id: old.id,
            title: old.title,
            source: old.source,
            language: old.language,
            modelPackID: old.modelPackID,
            createdAt: old.createdAt,
            durationSeconds: old.durationSeconds,
            text: text,
            filePath: old.filePath,
            words: old.words
        )
        save()
    }

    func delete(id: UUID) {
        records.removeAll { $0.id == id }
        save()
    }

    func clearAll() {
        records.removeAll()
        save()
    }

    func filtered(query: String) -> [TranscriptRecord] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return records }
        return records.filter {
            $0.title.lowercased().contains(q) ||
            $0.text.lowercased().contains(q) ||
            $0.language.lowercased().contains(q)
        }
    }

    private func save() {
        let dir = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? encoder.encode(records) else { return }
        try? data.write(to: storageURL, options: .atomic)
    }
}
