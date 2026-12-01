import Foundation
import Network
import Darwin
import FocusLockCore

let fm = FileManager.default
let base = Settings.directory

func fail(_ message: String) -> Never {
    fputs(message + "\n", stderr); exit(1)
}
func bootID() -> String {
    var size = 0
    guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0 else { fail("Cannot read boot identity.") }
    var buffer = [CChar](repeating: 0, count: size)
    guard sysctlbyname("kern.bootsessionuuid", &buffer, &size, nil, 0) == 0 else { fail("Cannot read boot identity.") }
    return String(cString: buffer)
}
func readData(_ path: String) throws -> Data? {
    if !fm.fileExists(atPath: path) { return nil }
    let attrs = try fm.attributesOfItem(atPath: path)
    guard attrs[.type] as? FileAttributeType == .typeRegular else { throw LockError("Refusing non-regular file: \(path)") }
    return try Data(contentsOf: URL(fileURLWithPath: path))
}
@discardableResult func writeIfChanged(_ data: Data, _ path: String, mode: Int = 0o644) throws -> Bool {
    if try readData(path) == data { return false }
    try data.write(to: URL(fileURLWithPath: path), options: .atomic)
    try fm.setAttributes([.posixPermissions: mode, .ownerAccountID: 0, .groupOwnerAccountID: 0], ofItemAtPath: path)
    return true
}
func run(_ executable: String, _ arguments: [String]) {
    let process = Process(); process.executableURL = URL(fileURLWithPath: executable); process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
    do { try process.run(); process.waitUntilExit() } catch { }
}
func plist(_ data: Data?) throws -> [String: Any] {
    guard let data else { return [:] }
    guard let value = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { throw LockError("Invalid preferences file.") }
    return value
}
func plistData(_ dictionary: [String: Any], agentNotice: Bool) throws -> Data {
    let data = try PropertyListSerialization.data(fromPropertyList: dictionary, format: .xml, options: 0)
    guard agentNotice else { return data }
    let xml = String(decoding: data, as: UTF8.self)
    return Data(xml.replacingOccurrences(of: "<plist version=\"1.0\">", with: "<!-- " + Settings.agentNotice + " -->\n<plist version=\"1.0\">").utf8)
}

struct PolicyBackup: Codable {
    let path: String
    let original: Data?
    let firefox: Bool
}

final class Enforcement {
    var backups: [PolicyBackup] = []
    let backupPath = base + "/policies-backup.json"
    var needsFlush = false
    init() throws {
        if let data = try readData(backupPath) { backups = try JSONDecoder().decode([PolicyBackup].self, from: data) }
    }
    func preparePolicy(_ path: String, firefox: Bool) throws {
        guard !backups.contains(where: { $0.path == path }) else { return }
        let original = try readData(path)
        _ = try plist(original)
        backups.append(PolicyBackup(path: path, original: original, firefox: firefox))
        try writeIfChanged(JSONEncoder().encode(backups), backupPath, mode: 0o600)
    }
    func policies(blocking: Bool) throws {
        if blocking {
            try fm.createDirectory(atPath: "/Library/Managed Preferences", withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
            let browsers = ["com.google.Chrome", "com.microsoft.Edge", "com.brave.Browser", "org.chromium.Chromium", "com.vivaldi.Vivaldi", "company.thebrowser.Browser"]
            for browser in browsers { try preparePolicy("/Library/Managed Preferences/\(browser).plist", firefox: false) }
            try preparePolicy("/Library/Managed Preferences/org.mozilla.firefox.plist", firefox: true)
        }
        for backup in backups {
            let original = try plist(backup.original)
            let existing = try readData(backup.path)
            var current = try plist(existing)
            if backup.firefox {
                var filter = current["WebsiteFilter"] as? [String: Any] ?? [:]
                let originalFilter = original["WebsiteFilter"] as? [String: Any] ?? [:]
                let patterns = Settings.domains.map { "*://*.\($0)/*" }
                let originalBlocks = originalFilter["Block"] as? [String] ?? []
                var blocks = filter["Block"] as? [String] ?? []
                if blocking {
                    blocks = Array(Set(blocks + patterns)).sorted()
                    current["EnterprisePoliciesEnabled"] = true
                } else {
                    blocks.removeAll { patterns.contains($0) && !originalBlocks.contains($0) }
                    if (current["EnterprisePoliciesEnabled"] as? Bool) == true { current["EnterprisePoliciesEnabled"] = original["EnterprisePoliciesEnabled"] }
                }
                if blocks.isEmpty && originalFilter["Block"] == nil { filter.removeValue(forKey: "Block") } else { filter["Block"] = blocks }
                if filter.isEmpty && original["WebsiteFilter"] == nil { current.removeValue(forKey: "WebsiteFilter") } else { current["WebsiteFilter"] = filter }
            } else {
                let originalBlocks = original["URLBlocklist"] as? [String] ?? []
                var blocks = current["URLBlocklist"] as? [String] ?? []
                if blocking { blocks = Array(Set(blocks + Settings.domains)).sorted() }
                else { blocks.removeAll { Settings.domains.contains($0) && !originalBlocks.contains($0) } }
                if blocks.isEmpty && original["URLBlocklist"] == nil { current.removeValue(forKey: "URLBlocklist") } else { current["URLBlocklist"] = blocks }
            }
            if current.isEmpty && backup.original == nil {
                if fm.fileExists(atPath: backup.path) { try fm.removeItem(atPath: backup.path) }
            } else if !NSDictionary(dictionary: current).isEqual(to: try plist(existing)) || (blocking && !String(decoding: existing ?? Data(), as: UTF8.self).contains(Settings.agentNotice)) {
                try writeIfChanged(plistData(current, agentNotice: blocking), backup.path)
            }
        }
        if !blocking && !backups.isEmpty {
            backups = []
            try writeIfChanged(JSONEncoder().encode(backups), backupPath, mode: 0o600)
        }
    }
    func apply(blocking: Bool) -> [String] {
        var issues: [String] = []
        do {
            let path = "/etc/hosts"
            let original = try String(contentsOfFile: path, encoding: .utf8)
            let updated = try hostsContent(original, blocking: blocking)
            if original != updated { try writeIfChanged(Data(updated.utf8), path); needsFlush = true }
        } catch { issues.append("Hosts: \(error.localizedDescription)") }
        do {
            if !fm.fileExists(atPath: "/etc/resolver") { try fm.createDirectory(atPath: "/etc/resolver", withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755]) }
            for domain in Settings.dnsDomains {
                let path = "/etc/resolver/\(domain)"
                let marker = "# Managed by Focus Lock\n"
                let existing = try readData(path)
                if let existing, !String(decoding: existing, as: UTF8.self).hasPrefix(marker) { throw LockError("Existing resolver for \(domain) preserved; cannot install its block.") }
                if blocking {
                    let content = marker + "# " + Settings.agentNotice + "\n" + "domain \(domain)\nnameserver 127.0.0.1\nport \(Settings.dnsPort)\nsearch_order 1\ntimeout 1\n"
                    if try writeIfChanged(Data(content.utf8), path) { needsFlush = true }
                } else if existing != nil { try fm.removeItem(atPath: path); needsFlush = true }
            }
        } catch { issues.append("DNS: \(error.localizedDescription)") }
        do { try policies(blocking: blocking) } catch { issues.append("Browser policies: \(error.localizedDescription)") }
        if needsFlush {
            run("/usr/bin/dscacheutil", ["-flushcache"])
            run("/usr/bin/killall", ["-HUP", "mDNSResponder"])
            needsFlush = false
        }
        return issues
    }
}

final class DNSService {
    var listeners: [NWListener] = []
    let queue = DispatchQueue(label: "com.samberan.focuslock.dns")
    let lock = NSLock()
    var errors: [String: String] = ["UDP": "DNS UDP is starting.", "TCP": "DNS TCP is starting."]
    var issues: [String] { lock.lock(); defer { lock.unlock() }; return Array(errors.values).sorted() }
    func start() throws {
        for tcp in [false, true] {
            let name = tcp ? "TCP" : "UDP"
            let parameters = tcp ? NWParameters.tcp : NWParameters.udp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Settings.dnsPort)!)
            let listener = try NWListener(using: parameters)
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }; self.lock.lock(); defer { self.lock.unlock() }
                if case .ready = state { self.errors.removeValue(forKey: name) }
                if case .failed(let error) = state { self.errors[name] = "DNS \(name): \(error.localizedDescription)" }
            }
            listener.newConnectionHandler = { [weak self] connection in
                guard let self else { return }
                connection.start(queue: self.queue)
                self.queue.asyncAfter(deadline: .now() + 3) { connection.cancel() }
                if tcp { self.receiveTCP(connection) }
                else {
                    connection.receiveMessage { data, _, _, _ in
                        guard let data, let response = dnsResponse(data) else { connection.cancel(); return }
                        connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
                    }
                }
            }
            listener.start(queue: queue); listeners.append(listener)
        }
    }
    func receiveTCP(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 2, maximumLength: 2) { data, _, _, _ in
            guard let data, data.count == 2 else { connection.cancel(); return }
            let bytes = Array(data); let size = Int(bytes[0]) * 256 + Int(bytes[1])
            guard size >= 17, size <= 4096 else { connection.cancel(); return }
            connection.receive(minimumIncompleteLength: size, maximumLength: size) { query, _, _, _ in
                guard let query, query.count == size, let response = dnsResponse(query) else { connection.cancel(); return }
                var framed = Data([UInt8(response.count >> 8), UInt8(response.count & 255)]); framed.append(response)
                connection.send(content: framed, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }
}

let args = CommandLine.arguments
if args.count == 2, args[1] != "serve" {
    do {
        let result = try serviceRequest(args[1]); let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(result), as: UTF8.self)); exit(result.error == nil ? 0 : 1)
    } catch { fail(error.localizedDescription) }
}
guard args.count == 2, args[1] == "serve", getuid() == 0 else { fail("Usage: focuslockd serve (root) | status | request-unlock | cancel-unlock | unlock | lock") }
let statePath = base + "/state.json"
let thisBoot = bootID()
var state: LockState
let stateQueue = DispatchQueue(label: "com.samberan.focuslock.state")
let enforcement: Enforcement
let dns = DNSService()
do {
    guard let data = try readData(statePath) else { throw LockError("Missing installed state. Run the app installer.") }
    state = try JSONDecoder().decode(LockState.self, from: data)
    guard ["locked", "waiting", "ready", "unlocked"].contains(state.mode), state.remaining.isFinite, state.remaining >= 0 else { throw LockError("Invalid lock state.") }
    state.advance(now: continuousSeconds(), bootID: thisBoot)
    state.migrateWaitDuration()
    enforcement = try Enforcement()
    try dns.start()
} catch { fail(error.localizedDescription) }
let authorizedUID = state.ownerUID
var enforcementIssues: [String] = []
func saveState() throws { try writeIfChanged(JSONEncoder().encode(state), statePath, mode: 0o600) }
func tick() {
    state.advance(now: continuousSeconds(), bootID: thisBoot)
    do { try saveState() } catch { enforcementIssues = ["Could not save lock state: \(error.localizedDescription)"]; return }
    enforcementIssues = enforcement.apply(blocking: state.isBlocking)
}
stateQueue.sync { tick() }
let timer = DispatchSource.makeTimerSource(queue: stateQueue)
timer.schedule(deadline: .now() + 5, repeating: 5)
timer.setEventHandler { tick() }; timer.resume()

let serverFD = socket(AF_UNIX, SOCK_STREAM, 0)
guard serverFD >= 0 else { fail("Cannot create control socket.") }
unlink(Settings.socketPath)
var address = try socketAddress(Settings.socketPath)
let bound = withUnsafePointer(to: &address) { pointer in
    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(serverFD, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
}
guard bound == 0, chmod(Settings.socketPath, 0o666) == 0, listen(serverFD, 8) == 0 else { fail("Cannot bind control socket.") }
while true {
    let client = accept(serverFD, nil, nil)
    if client < 0 { if errno == EINTR { continue }; fail("Control socket failed.") }
    var uid: uid_t = 0; var gid: gid_t = 0
    guard getpeereid(client, &uid, &gid) == 0, uid == 0 || uid == authorizedUID else { close(client); continue }
    var timeout = timeval(tv_sec: 2, tv_usec: 0)
    setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    var noSignal: Int32 = 1
    setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
    var buffer = [UInt8](repeating: 0, count: 256)
    let count = Darwin.read(client, &buffer, buffer.count)
    if count > 0, let command = String(bytes: buffer.prefix(count), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) {
        let response: Data? = stateQueue.sync {
            var errorMessage: String?
            do {
                state.advance(now: continuousSeconds(), bootID: thisBoot)
                let previous = state
                try state.command(command)
                do { try saveState() } catch { state = previous; throw error }
                if command != "status" { enforcementIssues = enforcement.apply(blocking: state.isBlocking) }
            } catch { errorMessage = error.localizedDescription }
            let issues = enforcementIssues + (state.isBlocking ? dns.issues : [])
            let result = ServiceStatus(mode: state.mode, remaining: state.remaining, healthy: issues.isEmpty, issues: issues, error: errorMessage)
            return try? JSONEncoder().encode(result)
        }
        if var response { response.append(10); _ = response.withUnsafeBytes { Darwin.write(client, $0.baseAddress, $0.count) } }
    }
    close(client)
}
