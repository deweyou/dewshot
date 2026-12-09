import Foundation
import Sparkle

@MainActor
final class WebsiteUpdater: NSObject, SPUUpdaterDelegate {
    static let shared = WebsiteUpdater()

    var isCaptureBusy: () -> Bool = { false }
    private(set) var isInstalling = false
    private var pendingInstall: Task<Void, Never>?

    private lazy var controller: SPUStandardUpdaterController = {
        let controller = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: self,
            userDriverDelegate: nil
        )
        controller.updater.userAgentString = "DewShot Updater"
        controller.startUpdater()
        return controller
    }()

    var updater: SPUUpdater? {
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") is String,
              Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") is String else {
            return nil
        }
        return controller.updater
    }

    func updater(
        _ updater: SPUUpdater,
        shouldPostponeRelaunchForUpdate item: SUAppcastItem,
        untilInvokingBlock install: @escaping () -> Void
    ) -> Bool {
        guard isCaptureBusy() else { return false }
        pendingInstall = Task {
            while isCaptureBusy() {
                do {
                    try await Task.sleep(for: .milliseconds(250))
                } catch {
                    return
                }
            }
            install()
        }
        return true
    }

    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        isInstalling = true
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        isInstalling = false
        pendingInstall?.cancel()
        pendingInstall = nil
    }
}
