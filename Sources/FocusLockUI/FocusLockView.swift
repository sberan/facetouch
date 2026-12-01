import SwiftUI
import AppKit
import FocusLockCore

@MainActor public final class FocusLockModel: ObservableObject {
    @Published public var status: ServiceStatus?
    @Published public var message = "Connecting to the background service…"
    @Published public var busy = false
    @Published public var unavailable = true
    @Published public var updateAvailable = false
    private var timer: Timer?
    public init() {
        checkForUpdate()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
    }
    private func checkForUpdate() {
        if let helper = Bundle.main.url(forResource: "focuslockd", withExtension: nil),
           let bundled = try? Data(contentsOf: helper),
           let installed = try? Data(contentsOf: URL(fileURLWithPath: Settings.directory + "/focuslockd")) {
            updateAvailable = bundled != installed
        }
    }
    public var menuTitle: String {
        guard !unavailable, let status else { return "Focus Lock — Set up or repair…" }
        if !status.healthy { return "Focus Lock — Needs attention…" }
        switch status.mode {
        case "waiting": return "Focus Lock — Unlock wait in progress…"
        case "ready": return "Focus Lock — Ready to unlock…"
        case "unlocked": return "Focus Lock — Websites unblocked…"
        default: return "Focus Lock — X & Reddit blocked…"
        }
    }
    public func refresh() {
        guard !busy else { return }

        Task {
            let result = await Task.detached { Result { try serviceRequest("status") } }.value
            switch result {
            case .success(let status): self.status = status; unavailable = false; message = status.error ?? ""
            case .failure(let error): unavailable = true; message = error.localizedDescription
            }
        }
    }
    public func command(_ command: String) {
        busy = true
        Task {
            let result = await Task.detached { Result { try serviceRequest(command) } }.value
            busy = false
            switch result {
            case .success(let status): self.status = status; unavailable = false; message = status.error ?? ""
            case .failure(let error): message = error.localizedDescription; unavailable = true
            }
        }
    }
    public func install() {
        guard let script = Bundle.main.path(forResource: "install-focus-lock", ofType: "sh") else { message = "Installer is missing from the app."; return }
        busy = true; message = "Approve the macOS administrator prompt to install the blocker."
        let appPath = Bundle.main.bundlePath
        let shellQuote: (String) -> String = { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let command = "/bin/bash " + shellQuote(script) + " " + shellQuote(appPath) + " " + String(getuid())
        let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        Task {
            let result = await Task.detached { () -> String? in
                var error: NSDictionary?
                NSAppleScript(source: "do shell script \"\(escaped)\" with administrator privileges")?.executeAndReturnError(&error)
                return error?[NSAppleScript.errorMessage] as? String
            }.value
            busy = false
            if let result { message = result } else { checkForUpdate(); refresh() }
        }
    }
}

@MainActor public struct FocusLockView: View {
    @ObservedObject var model: FocusLockModel
    public init(model: FocusLockModel) { self.model = model }
    @State private var confirmUnlock = false
    private let ink = Color(red: 0.13, green: 0.19, blue: 0.17)
    private var mode: String { model.status?.mode ?? "missing" }
    private var title: String {
        if model.unavailable { return "Set your attention free." }
        if model.status?.healthy == false { return "The block needs attention." }
        switch mode {
        case "waiting": return "Let the impulse pass."
        case "ready": return "Your wait is complete."
        case "unlocked": return "The block is off."
        default: return "Your attention is yours."
        }
    }
    private var remaining: String {
        let seconds = max(0, Int(ceil(model.status?.remaining ?? 0)))
        return String(format: "%02d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Image(systemName: "lock.shield.fill").font(.system(size: 25)).foregroundStyle(ink)
                Text("FACETOUCH · FOCUS LOCK").font(.system(size: 12, weight: .bold, design: .rounded)).tracking(2.5)
                Spacer()
                HStack(spacing: 6) {
                    Circle().fill(model.unavailable || model.status?.healthy == false ? Color.orange : mode == "unlocked" ? .gray : .green).frame(width: 7, height: 7)
                    Text(model.unavailable ? "Not connected" : mode == "unlocked" ? "Off" : model.status?.healthy == false ? "Check setup" : "Service running").font(.caption)
                }
            }
            Text(title).font(.system(size: 33, weight: .medium, design: .serif)).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                siteRow("X / Twitter", subtitle: "x.com · twitter.com", symbol: "xmark")
                Divider().padding(.horizontal, 18)
                siteRow("Reddit", subtitle: "reddit.com · old.reddit.com", symbol: "bubble.left.and.bubble.right")
            }.background(.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 16))
            if model.unavailable {
                Text("Always blocked. A 15-minute wait to unlock. The background service keeps working when face detection is paused, FaceTouch is closed, or your Mac restarts.").font(.system(size: 14)).lineSpacing(4)
                Button(action: model.install) { Text("Install & block X and Reddit").frame(maxWidth: .infinity).padding(.vertical, 8) }.buttonStyle(.borderedProminent).tint(ink)
                Text("Requires a macOS administrator prompt. While blocking, iCloud Private Relay is unavailable so Safari cannot route around the DNS block. Your VPN settings stay unchanged.").font(.caption).foregroundStyle(.secondary)
            } else {
                if model.updateAvailable {
                    Button("Install update…") { model.install() }.buttonStyle(.borderedProminent).tint(ink)
                    Text("Updates preserve your block and the 15-minute unlock wait. macOS will ask for administrator authentication.").font(.caption).foregroundStyle(.secondary)
                }
                switch mode {
                case "waiting":
                    VStack(alignment: .leading, spacing: 6) {
                        Text(remaining).font(.system(size: 42, weight: .light, design: .monospaced)).monospacedDigit()
                        Text("Until you can unlock. Both sites remain blocked.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Button("Cancel unlock request") { model.command("cancel-unlock") }.buttonStyle(.bordered)
                case "ready":
                    Text("X and Reddit stay blocked until you choose to unlock.").font(.subheadline)
                    HStack {
                        Button("Keep blocking") { model.command("cancel-unlock") }.buttonStyle(.borderedProminent).tint(ink)
                        Button("Unlock now") { model.command("unlock") }.buttonStyle(.bordered)
                    }
                case "unlocked":
                    Text("Turn the block back on whenever you're ready.").font(.subheadline)
                    Button("Block X & Reddit") { model.command("lock") }.buttonStyle(.borderedProminent).tint(ink)
                default:
                    Text("No pause button. No quick exception.\nAn unlock starts with a 15-minute wait.").font(.system(size: 16)).lineSpacing(5)
                    Button("Start 15-minute unlock wait…") { confirmUnlock = true }.buttonStyle(.bordered)
                }
                Text("Pausing face detection or quitting FaceTouch does not stop the block. Sleep counts toward the wait; time powered off does not. Changing the clock cannot shorten it.").font(.caption).foregroundStyle(.secondary).lineSpacing(3)
            }
            if !model.message.isEmpty { Text(model.message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
            if let issues = model.status?.issues, !issues.isEmpty { Text(issues.joined(separator: "\n")).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
            Spacer(minLength: 0)
            Text("A strong commitment tool, not an absolute lock against an administrator. Browser rules cover Chrome and Firefox; system DNS covers Safari and apps using macOS DNS. Custom proxies or other software can bypass these layers.").font(.system(size: 10)).foregroundStyle(.secondary).lineSpacing(2)
        }
        .padding(32).frame(width: 530, height: 665).background(Color(red: 0.95, green: 0.95, blue: 0.91)).foregroundStyle(ink)
        .disabled(model.busy)
        .overlay { if model.busy { ProgressView().padding(22).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14)) } }
        .alert("Start a 15-minute unlock wait?", isPresented: $confirmUnlock) {
            Button("Keep blocking", role: .cancel) { }
            Button("Start the wait") { model.command("request-unlock") }
        } message: { Text("X and Reddit stay blocked for the full wait. Afterward, you must explicitly choose Unlock now. You can cancel the request at any time.") }
    }
    func siteRow(_ name: String, subtitle: String, symbol: String) -> some View {
        HStack(spacing: 15) {
            Image(systemName: symbol).font(.system(size: 22)).frame(width: 28)
            VStack(alignment: .leading, spacing: 4) { Text(name).font(.headline); Text(subtitle).font(.caption).foregroundStyle(.secondary) }
            Spacer()
            Image(systemName: mode == "unlocked" ? "lock.open" : "lock.fill").foregroundStyle(.secondary)
        }.padding(18)
    }
}
