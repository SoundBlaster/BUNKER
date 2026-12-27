import Foundation

public struct Request: Equatable, Sendable {
    public enum Mode: String, CaseIterable, Sendable { case exact, semantic, hybrid }
    public enum Role: String, CaseIterable, Sendable { case any, user, assistant, title }

    public var query = ""
    public var mode: Mode = .exact
    public var role: Role = .any
    public var project: String?
    public var since: String?
    public var until: String?

    public init() {}
    public var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var hasFilters: Bool { project != nil || role != .any || since != nil || until != nil }
    public static let resultLimit = 20
}

public struct Hit: Identifiable, Decodable, Sendable {
    public let conversationId: UUID
    public let title: String
    public let project: String?
    public let role: String?
    public let snippet: String?
    public let messageIndex: Int?
    public let messageId: String?
    public let offset: Int?
    public let updateTime: Double?

    public var id: UUID { conversationId }
    public var source: URL {
        URL(string: "https://chatgpt.com/c/" + id.uuidString.lowercased())!
    }
    public var updated: Date? { updateTime.map(Date.init(timeIntervalSince1970:)) }
}

public struct Transcript: Decodable, Sendable {
    public struct Message: Decodable, Sendable {
        public let messageId: String
        public let role: String
        public let content: String
        public let createTime: Double?
    }

    public let conversationId: UUID
    public let title: String
    public let messages: [Message]

    /// A sync can replace a branch between the search and the user's selection.
    public func index(for hit: Hit) -> Int? {
        guard hit.id == conversationId, let index = hit.messageIndex else { return nil }
        if messages.indices.contains(index), hit.messageId == nil || messages[index].messageId == hit.messageId {
            return index
        }
        guard let id = hit.messageId else { return nil }
        return messages.firstIndex { $0.messageId == id }
    }
}

public struct Inventory: Sendable {
    public let projects: [String]
    public let recent: [Hit]
}

public enum SearchError: Error, LocalizedError, Sendable {
    case archive, unreadable, binary, connection, query, service, index, invalid

    public var errorDescription: String? {
        switch self {
        case .archive: "Выберите папку аккаунта с catalog.json и dialogs или саму папку dialogs."
        case .unreadable: "Диалог недоступен. Подключите диск с архивом и обновите данные."
        case .binary: "Не найден ~/.local/bin/CloudSearchMCP. Установите поисковый сервер ChatGPTDialogs."
        case .connection: "Нет ответа от CloudSearchMCP. Проверьте архив и повторите поиск."
        case .query: "Введите от 1 до 256 символов."
        case .service: "Поиск по смыслу недоступен. Запустите make rag-up в ChatGPTDialogs или выберите точный поиск."
        case .index: "Локальный индекс недоступен или не готов. Выберите точный поиск."
        case .invalid: "Не удалось прочитать данные ChatGPTDialogs. Обновите архив и повторите попытку."
        }
    }
}

extension JSONDecoder {
    static func archive() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}
