import Foundation
import MCP
import System

/// One local server per open archive. Queries and results only travel over its pipes.
public actor SearchEngine {
    private final class Session: Sendable {
        let client = Client(
            name: "BUNKER",
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        )
        let input = Pipe()
        let output = Pipe()
        let process = Process()

        init(folder: URL) throws {
            let home = FileManager.default.homeDirectoryForCurrentUser
            let executable = home.appending(path: ".local/bin/CloudSearchMCP")
            guard FileManager.default.isExecutableFile(atPath: executable.path) else { throw SearchError.binary }
            process.executableURL = executable
            process.arguments = ["--dialogs", folder.path]
            process.currentDirectoryURL = home
            process.standardInput = input
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
        }

        func connect() async throws {
            let transport = StdioTransport(
                input: FileDescriptor(rawValue: output.fileHandleForReading.fileDescriptor),
                output: FileDescriptor(rawValue: input.fileHandleForWriting.fileDescriptor)
            )
            _ = try await client.connect(transport: transport)
        }

        deinit {
            try? input.fileHandleForWriting.close()
            try? output.fileHandleForReading.close()
            if process.isRunning { process.terminate() }
        }
    }

    private let folder: URL
    private var connection: Task<Session, Error>?

    public init(folder: URL) { self.folder = folder }

    public func close() async {
        let pending = connection
        connection = nil
        if let session = try? await pending?.value { await session.client.disconnect() }
    }

    private func server() async throws -> Session {
        if let connection { return try await connection.value }
        let opening = Task { [folder] in
            let session = try Session(folder: folder)
            try await session.connect()
            return session
        }
        connection = opening
        return try await opening.value
    }

    public func search(_ request: Request) async throws -> [Hit] {
        guard (1...256).contains(request.term.count) else { throw SearchError.query }
        var args: [String: Value] = ["query": .string(request.term), "mode": .string(request.mode.rawValue),
                                     "limit": .int(Request.resultLimit)]
        if request.role != .any { args["role"] = .string(request.role.rawValue) }
        if let project = request.project { args["project"] = .string(project) }
        if let since = request.since { args["since"] = .string(since) }
        if let until = request.until { args["until"] = .string(until) }

        do {
            let session = try await server()
            try Task.checkCancellation()
            let result = try await session.client.callTool(name: "search_dialogs", arguments: args)
            try Task.checkCancellation()
            guard let text = result.content.first?.textValue else { throw SearchError.invalid }
            if result.isError {
                if text.contains("Qdrant") { throw SearchError.service }
                if text.contains("RAG") { throw SearchError.index }
                if text.contains("Archive unavailable") { throw SearchError.unreadable }
                throw SearchError.invalid
            }
            return try JSONDecoder.archive().decode([Hit].self, from: Data(text.utf8))
        } catch let error as SearchError {
            throw error
        } catch {
            try Task.checkCancellation()
            await close()
            throw SearchError.connection
        }
    }
}
