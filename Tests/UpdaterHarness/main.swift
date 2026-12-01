import AppKit
import CryptoKit
import Sparkle

if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--generate-key" {
    let key = Curve25519.Signing.PrivateKey()
    let path = CommandLine.arguments[2]
    FileManager.default.createFile(atPath: path, contents: Data(key.rawRepresentation.base64EncodedString().utf8), attributes: [.posixPermissions: 0o600])
    print(key.publicKey.rawRepresentation.base64EncodedString())
    exit(0)
}

final class UpdaterTestDelegate: NSObject, NSApplicationDelegate, SPUUpdaterDelegate {
    lazy var controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        controller.startUpdater()
        controller.updater.checkForUpdatesInBackground()
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { exit(99) }
    }

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        print("READY_TO_INSTALL")
        fflush(stdout)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
        return false
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        if let error {
            let error = error as NSError
            print("UPDATE_ERROR \(error.domain) \(error.code): \(error.localizedDescription)")
            fflush(stdout)
            exit(2)
        }
    }
}

let application = NSApplication.shared
let delegate = UpdaterTestDelegate()
application.delegate = delegate
application.run()
