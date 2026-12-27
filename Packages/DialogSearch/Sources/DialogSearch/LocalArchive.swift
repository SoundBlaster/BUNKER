import Foundation

/// Only normalized, regular JSON files directly under dialogs/ can be opened.
public actor LocalArchive {
    private struct Catalog: Decodable {
        struct Entry: Decodable {
            let id: UUID
            let title: String
            let gizmoId: String?
            let updateTime: String?
            let createTime: String?
        }
        let projects: [String: String]
        let conversations: [Entry]
    }

    public nonisolated let folder: URL
    private var files: [UUID: URL] = [:]

    public init(folder: URL) {
        self.folder = folder.lastPathComponent == "dialogs" ? folder : folder.appending(path: "dialogs")
    }

    private func scan() throws -> [UUID: URL] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        let entries = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
                                                                   options: [.skipsHiddenFiles])
        var table: [UUID: URL] = [:]
        for url in entries where url.pathExtension == "json" {
            try Task.checkCancellation()
            let info = try url.resourceValues(forKeys: keys)
            let name = url.deletingPathExtension().lastPathComponent
            guard info.isRegularFile == true, info.isSymbolicLink == false,
                  let id = UUID(uuidString: String(name.suffix(36))) else { continue }
            guard table[id] == nil else { throw SearchError.invalid }
            table[id] = url
        }
        return table
    }

    public func inventory() throws -> Inventory {
        let url = folder.deletingLastPathComponent().appending(path: "catalog.json")
        guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
              let data = try? Data(contentsOf: url) else { throw SearchError.archive }
        let catalog = try JSONDecoder.archive().decode(Catalog.self, from: data)
        let table = try scan()
        let full = ISO8601DateFormatter()
        full.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let short = ISO8601DateFormatter()
        var seen = Set<UUID>()
        let recent = catalog.conversations.compactMap { entry -> Hit? in
            guard table[entry.id] != nil, seen.insert(entry.id).inserted else { return nil }
            let date = (entry.updateTime ?? entry.createTime).flatMap { full.date(from: $0) ?? short.date(from: $0) }
            return Hit(conversationId: entry.id, title: entry.title,
                       project: entry.gizmoId.flatMap { catalog.projects[$0] }, role: nil, snippet: nil,
                       messageIndex: nil, messageId: nil, offset: nil, updateTime: date?.timeIntervalSince1970)
        }.sorted { ($0.updateTime ?? 0) > ($1.updateTime ?? 0) }
        files = table
        let projects = Set(catalog.projects.values).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return Inventory(projects: projects, recent: recent)
    }

    /// Decode and prepare the selected conversation away from the UI actor.
    public func reading(_ hit: Hit, term: String) throws -> (Transcript, ReadingPlan) {
        try Task.checkCancellation()
        let text = try read(hit.id)
        try Task.checkCancellation()
        return (text, ReadingPlan(text, hit: hit, term: term))
    }

    public func read(_ id: UUID) throws -> Transcript {
        if files[id] == nil { files = try scan() }
        guard let file = files[id],
              (try? FileManager.default.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType) == .typeRegular,
              let data = try? Data(contentsOf: file) else { throw SearchError.unreadable }
        let transcript = try JSONDecoder.archive().decode(Transcript.self, from: data)
        guard transcript.conversationId == id else { throw SearchError.invalid }
        return transcript
    }
}
