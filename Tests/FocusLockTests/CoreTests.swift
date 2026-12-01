import XCTest
@testable import FocusLockCore

final class CoreTests: XCTestCase {
    func testDomainBoundaries() {
        for host in ["x.com", "www.x.com", "old.reddit.com", "API.REDDIT.COM.", "v.redd.it", "pbs.twimg.com"] { XCTAssertTrue(blockedDomain(host), host) }
        for host in ["example.com", "notreddit.com", "reddit.com.example.com", "x.ai", "github.com"] { XCTAssertFalse(blockedDomain(host), host) }
    }
    func testFullWaitAndExplicitUnlock() throws {
        var state = LockState(ownerUID: 502, now: 100, bootID: "a")
        XCTAssertThrowsError(try state.command("unlock"))
        try state.command("request-unlock")
        state.advance(now: 101, bootID: "a")
        XCTAssertEqual(state.remaining, 899)
        XCTAssertThrowsError(try state.command("unlock"))
        XCTAssertThrowsError(try state.command("request-unlock"))
        state.advance(now: 1_000, bootID: "a")
        XCTAssertEqual(state.mode, "ready"); XCTAssertTrue(state.isBlocking)
        try state.command("unlock"); XCTAssertFalse(state.isBlocking)
        try state.command("lock"); XCTAssertTrue(state.isBlocking)
    }
    func testRebootDoesNotSkipWaitAndCancellationResetsIt() throws {
        var state = LockState(ownerUID: 502, now: 1_000, bootID: "a")
        try state.command("request-unlock")
        state.advance(now: 1_060, bootID: "a")
        state = try JSONDecoder().decode(LockState.self, from: JSONEncoder().encode(state))
        state.advance(now: 50, bootID: "b")
        XCTAssertEqual(state.remaining, 840)
        state.advance(now: 100, bootID: "b")
        XCTAssertEqual(state.remaining, 790)
        try state.command("cancel-unlock")
        XCTAssertEqual(state.mode, "locked")
        try state.command("request-unlock")
        XCTAssertEqual(state.remaining, 900)
    }
    func testExisting24HourWaitMigratesWithoutRestartingElapsedTime() throws {
        let legacy = Data(#"{"mode":"waiting","remaining":85800,"lastTick":100,"bootID":"a","ownerUID":502}"#.utf8)
        var state = try JSONDecoder().decode(LockState.self, from: legacy)
        state.migrateWaitDuration()
        XCTAssertEqual(state.remaining, 300)
        XCTAssertEqual(state.mode, "waiting")
        state.migrateWaitDuration()
        XCTAssertEqual(state.remaining, 300)
        state.advance(now: 400, bootID: "a")
        XCTAssertEqual(state.mode, "ready")
        XCTAssertTrue(state.isBlocking)
    }
    func testElapsedLegacyWaitBecomesReadyButStaysBlocked() throws {
        let legacy = Data(#"{"mode":"waiting","remaining":82800,"lastTick":100,"bootID":"a","ownerUID":502}"#.utf8)
        var state = try JSONDecoder().decode(LockState.self, from: legacy)
        state.migrateWaitDuration()
        XCTAssertEqual(state.mode, "ready")
        XCTAssertTrue(state.isBlocking)
    }
    func testHostsPreserveExistingAndAreIdempotent() throws {
        let original = "127.0.0.1 localhost\n::1 localhost\n10.0.0.2 work.internal\n"
        let blocked = try hostsContent(original, blocking: true)
        XCTAssertTrue(blocked.hasPrefix(original)); XCTAssertTrue(blocked.contains("0.0.0.0 old.reddit.com"))
        XCTAssertEqual(try hostsContent(blocked, blocking: true), blocked)
        XCTAssertEqual(try hostsContent(blocked, blocking: false), original)
        XCTAssertThrowsError(try hostsContent(original + Settings.hostsStart, blocking: false))
    }
    func query(_ host: String) -> Data {
        var bytes: [UInt8] = [0x12, 0x34, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0]
        for label in host.split(separator: ".") { bytes.append(UInt8(label.utf8.count)); bytes.append(contentsOf: label.utf8) }
        bytes.append(contentsOf: [0, 0, 1, 0, 1]); return Data(bytes)
    }
    func testDNSBlocksAllSubdomainsAndRefusesUnrelatedTraffic() throws {
        let blocked = try XCTUnwrap(dnsResponse(query("new.subdomain.reddit.com")))
        XCTAssertEqual(blocked[3] & 0xF, 3)
        XCTAssertEqual(blocked.prefix(2), Data([0x12, 0x34]))
        XCTAssertEqual(blocked[5], 1); XCTAssertEqual(blocked[7], 0)
        XCTAssertEqual(try XCTUnwrap(dnsResponse(query("github.com")))[3] & 0xF, 5)
        XCTAssertNil(dnsResponse(Data([1, 2, 3])))
        var malformed = query("x.com"); malformed[12] = 0xc0
        XCTAssertNil(dnsResponse(malformed))
    }
}
