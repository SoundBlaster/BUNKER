import Foundation
import Observation
import Security

/// Local, app-specific Keychain item. Never replace an existing credential during setup.
struct LockCredential {
    var exists: () throws -> Bool
    var create: (Data) throws -> Void
    var matches: (Data) throws -> Bool

    static func keychain() -> Self {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "ru.egormerkushev.bunker.manual-lock",
            kSecAttrAccount as String: "archive-pin",
            kSecAttrSynchronizable as String: false
        ]
        struct Unavailable: Error {}
        return Self(exists: {
            switch SecItemCopyMatching(query as CFDictionary, nil) {
            case errSecSuccess: return true
            case errSecItemNotFound: return false
            default: throw Unavailable()
            }
        }, create: { digits in
            var item = query
            item[kSecValueData as String] = digits
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw Unavailable() }
        }, matches: { digits in
            var item = query
            item[kSecReturnData as String] = true
            var value: CFTypeRef?
            guard SecItemCopyMatching(item as CFDictionary, &value) == errSecSuccess,
                  let saved = value as? Data else { throw Unavailable() }
            return digits == saved
        })
    }
}

@MainActor @Observable
final class ArchiveLock {
    enum Phase { case open, setup, confirm, locked, unavailable }
    private(set) var phase: Phase
    private(set) var error: String?
    private(set) var count = 0
    private(set) var retrySeconds = 0
    @ObservationIgnored private var digits = Data()
    @ObservationIgnored private var first = Data()
    private let credential: LockCredential
    private let defaults: UserDefaults
    private static let flag = "archive.manualLock.active"
    private static let retry = "archive.manualLock.retry"
    private static let failures = "archive.manualLock.failures"

    init(credential: LockCredential = .keychain(), defaults: UserDefaults = .standard) {
        self.credential = credential
        self.defaults = defaults
        phase = defaults.bool(forKey: Self.flag) ? .locked : .open
        refreshRetry()
    }

    /// Use the saved deadline after a relaunch or sleep. No continuous frame loop.
    func refreshRetry(now: Date = .now) {
        guard phase == .locked, let date = defaults.object(forKey: Self.retry) as? Date else {
            retrySeconds = 0
            return
        }
        retrySeconds = max(0, Int(ceil(date.timeIntervalSince(now))))
        if retrySeconds == 0 { defaults.removeObject(forKey: Self.retry) }
    }

    func lock() {
        guard phase == .open else { return }
        do {
            if try credential.exists() { engage() }
            else { phase = .setup }
        } catch {
            phase = .unavailable
            self.error = "НЕТ ДОСТУПА К СВЯЗКЕ КЛЮЧЕЙ"
        }
    }

    private func engage() {
        defaults.set(true, forKey: Self.flag)
        phase = .locked
    }

    func cancel() {
        guard phase != .locked else { return }
        digits.removeAll()
        first.removeAll()
        count = 0
        error = nil
        phase = .open
    }

    func input(_ id: String, now: Date = .now) {
        guard phase != .open, phase != .unavailable else { return }
        refreshRetry(now: now)
        guard retrySeconds == 0 else { return }
        error = nil
        if id == "clearCode" { digits.removeAll() }
        else if id == "erase" { _ = digits.popLast() }
        else if id.hasPrefix("key."), id.utf8.count == 5, let byte = id.utf8.last, (48...57).contains(byte) {
            digits.append(byte)
        } else { return }
        count = digits.count
        guard count == 6 else { return }
        defer { digits.removeAll(); count = 0 }
        do {
            switch phase {
            case .setup:
                first = digits
                phase = .confirm
            case .confirm:
                defer { first.removeAll() }
                guard first == digits else {
                    error = "КОДЫ НЕ СОВПАЛИ · ЗАДАЙТЕ ЗАНОВО"
                    phase = .setup
                    return
                }
                try credential.create(digits)
                engage()
            case .locked:
                guard try credential.matches(digits) else {
                    let failures = defaults.integer(forKey: Self.failures) + 1
                    defaults.set(failures, forKey: Self.failures)
                    if failures >= 5 {
                        defaults.set(now.addingTimeInterval(30), forKey: Self.retry)
                        refreshRetry(now: now)
                    } else { error = "НЕВЕРНЫЙ КОД" }
                    return
                }
                for key in [Self.flag, Self.retry, Self.failures] { defaults.removeObject(forKey: key) }
                phase = .open
            case .open, .unavailable: break
            }
        } catch {
            if phase == .confirm { phase = .setup }
            self.error = "ОШИБКА СВЯЗКИ КЛЮЧЕЙ"
        }
    }
}
