import Foundation
import Observation
import OSLog

let shortcutLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "dev.deweyou.dewshot", category: "GlobalShortcuts")

@MainActor @Observable
final class ShortcutRecovery {
    enum Trigger: String {
        case launch, menu, settings, wake, session, editingEnded
    }

    enum State: Equatable {
        case idle, retrying, registered, failed(String)
    }

    private(set) var state = State.idle
    private(set) var isSuspended = false
    @ObservationIgnored private var retry: Task<Void, Never>?
    private let delays: [Duration]
    private let attempt: @MainActor (_ rebuild: Bool) -> String?
    private let launchFailure: @MainActor (String) -> Void

    init(
        delays: [Duration] = [.seconds(1), .seconds(3), .seconds(10)],
        attempt: @escaping @MainActor (Bool) -> String?,
        launchFailure: @escaping @MainActor (String) -> Void = { _ in }
    ) {
        self.delays = delays
        self.attempt = attempt
        self.launchFailure = launchFailure
    }

    func suspend() {
        retry?.cancel()
        retry = nil
        isSuspended = true
        state = .idle
    }

    func resume() {
        isSuspended = false
        recover(.editingEnded)
    }

    @discardableResult
    func recover(_ trigger: Trigger) -> Task<Void, Never>? {
        guard !isSuspended else { return nil }
        retry?.cancel()
        retry = nil
        shortcutLog.notice("Registering shortcuts: \(trigger.rawValue, privacy: .public)")
        let rebuild = trigger != .launch && trigger != .editingEnded
        guard let initialError = attempt(rebuild) else {
            state = trigger == .settings ? .registered : .idle
            return nil
        }
        state = .retrying
        retry = Task { [weak self, delays] in
            var message = initialError
            for delay in delays {
                do { try await Task.sleep(for: delay) } catch { return }
                guard let self, !Task.isCancelled else { return }
                // Keep successful registrations in place while retrying missing ones.
                if let error = self.attempt(false) {
                    message = error
                } else {
                    self.state = trigger == .settings ? .registered : .idle
                    shortcutLog.notice("Shortcut retry succeeded")
                    return
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.state = .failed(message)
            shortcutLog.error("Shortcut retries exhausted")
            if trigger == .launch { self.launchFailure(message) }
        }
        return retry
    }
}
