import Foundation
import SQLite3

enum L10n {
    static let locale = Locale(identifier: "en_US")
    static func tr(_ text: String, _ args: CVarArg...) -> String { String(format: text, arguments: args) }
}

@main
struct LocalProviderCostTests {
    static func expect(_ result: Bool, _ label: String) {
        guard result else { print("FAIL \(label)"); exit(1) }
        print("PASS \(label)")
    }
    static func varint(_ n: UInt64) -> Data {
        var n = n, out = Data()
        while n >= 128 { out.append(UInt8(n & 127) | 128); n >>= 7 }
        out.append(UInt8(n)); return out
    }
    static func integer(_ field: Int, _ value: Int) -> Data {
        varint(UInt64(field << 3)) + varint(UInt64(value))
    }
    static func bytes(_ field: Int, _ value: Data) -> Data {
        varint(UInt64(field << 3 | 2)) + varint(UInt64(value.count)) + value
    }
    static func generation(id: String = "call-1", model: String = "gemini-3.8-flash") -> Data {
        let usage = integer(2, 1000) + integer(3, 200) + integer(5, 4000)
            + integer(9, 120) + integer(10, 80) + bytes(7, Data(id.utf8))
        let chat = bytes(4, usage) + bytes(19, Data(model.utf8))
        return bytes(1, chat) + bytes(2, Data([1, 2]))
    }
    static func createDB(_ path: URL, date: Date, journalMode: String? = nil,
                         id: String = "call-1", trajectory: String? = nil) {
        var db: OpaquePointer?
        expect(sqlite3_open(path.path, &db) == SQLITE_OK, "create isolated fixture")
        defer { sqlite3_close(db) }
        let metadata = bytes(1, integer(1, Int(date.timeIntervalSince1970)))
        func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
        if let journalMode {
            expect(sqlite3_exec(db, "PRAGMA journal_mode=\(journalMode)", nil, nil, nil) == SQLITE_OK, "set fixture journal mode")
        }
        if let trajectory {
            let meta = "CREATE TABLE trajectory_meta(trajectory_id TEXT); INSERT INTO trajectory_meta VALUES('\(trajectory)');"
            expect(sqlite3_exec(db, meta, nil, nil, nil) == SQLITE_OK, "write trajectory fixture")
        }
        let sql = """
        CREATE TABLE steps(idx INTEGER, metadata BLOB);
        CREATE TABLE gen_metadata(idx INTEGER, data BLOB);
        INSERT INTO steps VALUES(1, X'\(hex(metadata))'),(2, X'\(hex(metadata))');
        INSERT INTO gen_metadata VALUES(0, X'\(hex(generation(id: id)))');
        """
        expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, "write metadata fixture")
    }
    /// Copies a WAL database while its writer is still open: the main file has the
    /// steps, and the model call exists only in the copied -wal file.
    static func createPendingWALDB(_ path: URL, writer: URL, date: Date) {
        var db: OpaquePointer?
        expect(sqlite3_open(writer.path, &db) == SQLITE_OK, "create pending WAL writer")
        defer { sqlite3_close(db) }
        let metadata = bytes(1, integer(1, Int(date.timeIntervalSince1970)))
        func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
        let setup = """
        PRAGMA journal_mode=WAL;
        PRAGMA wal_autocheckpoint=0;
        CREATE TABLE steps(idx INTEGER, metadata BLOB);
        CREATE TABLE gen_metadata(idx INTEGER, data BLOB);
        INSERT INTO steps VALUES(1, X'\(hex(metadata))'),(2, X'\(hex(metadata))');
        PRAGMA wal_checkpoint(TRUNCATE);
        INSERT INTO gen_metadata VALUES(0, X'\(hex(generation()))');
        """
        expect(sqlite3_exec(db, setup, nil, nil, nil) == SQLITE_OK, "write pending WAL fixture")
        expect((try? FileManager.default.copyItem(atPath: writer.path, toPath: path.path)) != nil
            && (try? FileManager.default.copyItem(atPath: writer.path + "-wal", toPath: path.path + "-wal")) != nil,
               "copy an open WAL database without its -shm file")
    }
    static func testT3(home: URL, now: Date) throws {
        let fm = FileManager.default
        let cli = home.appendingPathComponent(".gemini/antigravity-cli/conversations")
        let profiles = home.appendingPathComponent(".t3/userdata/providers/antigravity")
        let first = profiles.appendingPathComponent("one/antigravity-acp/conversations")
        let second = profiles.appendingPathComponent("two/antigravity-acp/conversations")
        let discovery = T3LogRoots(home: home, environment: [:])
        func scan() -> LocalCostScan {
            AntigravityLogReader.scan(lookbackDays: nil, roots: discovery.antigravity(including: cli), now: now)
        }
        try fm.createDirectory(at: first, withIntermediateDirectories: true)
        let date = now.addingTimeInterval(-60)
        let original = first.appendingPathComponent("shared.db")
        createDB(original, date: date, id: "", trajectory: "first")
        expect(scan().events.count == 1, "T3-only history works without the CLI folder")
        for dir in [cli, second] { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        createDB(cli.appendingPathComponent("shared.db"), date: date, id: "", trajectory: "cli")
        createDB(second.appendingPathComponent("shared.db"), date: date, id: "", trajectory: "second")
        try fm.copyItem(at: original, to: second.appendingPathComponent("renamed.db"))
        createDB(cli.appendingPathComponent("known.db"), date: date)
        createDB(first.appendingPathComponent("copy.db"), date: date)
        let cliOnly = AntigravityLogReader.scan(lookbackDays: nil, root: cli, now: now)
        expect(cliOnly.events.count == 2, "explicit root stays isolated")
        let merged = scan()
        expect(merged.events.count == 4 && merged.notice == nil,
               "distinct trajectories survive identical filenames, row indices and times while copies count once")
        let ledgerURL = home.appendingPathComponent("test.sqlite3")
        let legacy = cliOnly.events.map { event in
            var old = event
            old.recordID = event.recordAliases.first ?? event.recordID
            old.recordAliases = []
            return old
        }
        let ledger = UsageLedger(url: ledgerURL)
        let saved = ledger.retain(legacy, source: .antigravity, now: now)
        expect(saved.saveError == nil && legacy.contains { $0.recordID == "shared:0" }, "seed original CLI ledger")
        let combined = ledger.retain(merged.events, source: .antigravity, now: now)
        expect(combined.saveError == nil && combined.events.count == 4,
               "multi-root capture preserves CLI identities without merging unrelated T3 calls")
        try fm.removeItem(at: first)
        try fm.removeItem(at: cli)
        try Data("broken".utf8).write(to: second.appendingPathComponent("invalid.db"))
        let remaining = scan()
        expect(remaining.events.count == 2 && remaining.unreadableFiles == 1, "one unreadable DB preserves other profiles")
        let reopened = UsageLedger(url: ledgerURL).retain(remaining.events, source: .antigravity, now: now)
        let summary = CostSummary.summarize(events: reopened.events, now: now)
        expect(reopened.saveError == nil && reopened.events.count == 4 && summary.today.tokens == 4 * 5200,
               "a surviving renamed copy does not inflate saved history after relaunch")

        let older = home.appendingPathComponent("older")
        let other = home.appendingPathComponent("other")
        for dir in [older, other] { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        let source = older.appendingPathComponent("a.db")
        createDB(source, date: date, id: "")
        createDB(older.appendingPathComponent("b.db"), date: date, id: "")
        createDB(other.appendingPathComponent("a.db"), date: date.addingTimeInterval(-1), id: "")
        try fm.copyItem(at: older.appendingPathComponent("b.db"), to: other.appendingPathComponent("b.db"))
        let olderScan = AntigravityLogReader.scan(lookbackDays: nil, roots: [older, other], now: now)
        expect(olderScan.events.count == 3, "older databases distinguish files and timestamps without recounting copies")
    }

    static func main() throws {
        let now = ISO8601DateFormatter().date(from: "2026-09-08T18:00:00Z") ?? Date()
        let record = AntigravityLogReader.record(generation: generation(), stepDates: [1: now, 2: now], fallbackID: "fallback")
        expect(record?.event.inputTokens == 1000 && record?.event.cacheReadTokens == 4000, "agy cache and uncached input stay disjoint")
        expect(record?.event.outputTokens == 200, "thinking is not added to output twice")
        expect(record?.event.model == "gemini-3.8-flash", "model identity comes from response")
        expect(AntigravityLogReader.record(generation: generation(), stepDates: [:], fallbackID: "x") == nil, "missing timestamp never assigned to today")
        expect(ProtobufFields(Data([10, 8, 1])) == nil, "truncated protobuf rejected")
        expect(ProtobufFields(Data(repeating: 255, count: 12)) == nil, "overflowing varint rejected")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        createDB(dir.appendingPathComponent("a.db"), date: now.addingTimeInterval(-3600))
        try FileManager.default.copyItem(at: dir.appendingPathComponent("a.db"), to: dir.appendingPathComponent("fork.db"))
        let scan = AntigravityLogReader.scan(lookbackDays: 10, root: dir, now: now)
        expect(scan.events.count == 1, "forked database and multiple steps count one model call")
        expect(scan.notice == nil, "successful local scan is complete")
        let summary = CostSummary.summarize(events: scan.events, now: now)
        expect(summary.today.tokens == 5200 && summary.month.tokens == 5200, "new provider feeds existing today and month totals")
        expect(summary.dailyTokens.reduce(0) { $0 + $1.tokens } == 5200, "new provider feeds activity history")
        expect(summary.recentByModel.first?.tokens == 1200, "model breakdown uses common billable token rule")
        expect(abs(summary.today.dollars - 0.0018) < 0.0000001, "Gemini public rates include cache discount")
        let walDir = dir.appendingPathComponent("wal", isDirectory: true)
        try FileManager.default.createDirectory(at: walDir, withIntermediateDirectories: true)
        let walDB = walDir.appendingPathComponent("closed.db")
        createDB(walDB, date: now.addingTimeInterval(-3600), journalMode: "WAL")
        // Apple's SQLite keeps empty -wal/-shm files after close; agy's does not.
        for suffix in ["-wal", "-shm"] where FileManager.default.fileExists(atPath: walDB.path + suffix) {
            try FileManager.default.removeItem(atPath: walDB.path + suffix)
        }
        let walScan = AntigravityLogReader.scan(lookbackDays: 10, root: walDir, now: now)
        expect(walScan.events.count == 1 && walScan.unreadableFiles == 0, "closed WAL database is read without its -shm file")
        expect(["-wal", "-shm"].allSatisfy { !FileManager.default.fileExists(atPath: walDB.path + $0) },
               "reading a closed WAL database leaves no files behind")
        let pendingDir = dir.appendingPathComponent("pending", isDirectory: true)
        try FileManager.default.createDirectory(at: pendingDir, withIntermediateDirectories: true)
        let pendingDB = pendingDir.appendingPathComponent("pending.db")
        let writer = dir.appendingPathComponent("writer", isDirectory: true)
        try FileManager.default.createDirectory(at: writer, withIntermediateDirectories: true)
        createPendingWALDB(pendingDB, writer: writer.appendingPathComponent("writer.db"), date: now.addingTimeInterval(-3600))
        let pendingWAL = (try FileManager.default.attributesOfItem(atPath: pendingDB.path + "-wal")[.size] as? NSNumber)?.intValue ?? 0
        expect(pendingWAL > 0 && !FileManager.default.fileExists(atPath: pendingDB.path + "-shm"), "fixture keeps committed rows only in the WAL")
        // A read-only connection creates the missing -shm itself when the directory is
        // writable, so make it read-only to reach the failed-open path.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: pendingDir.path)
        let pendingScan = AntigravityLogReader.scan(lookbackDays: 10, root: pendingDir, now: now)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: pendingDir.path)
        expect(pendingScan.events.isEmpty && pendingScan.unreadableFiles == 1,
               "WAL with data is reported unreadable instead of read from an older main file")
        let future = AntigravityLogReader.scan(lookbackDays: 10, root: dir, now: now.addingTimeInterval(-7200))
        expect(future.events.isEmpty, "future-dated calls excluded")
        try Data("not sqlite".utf8).write(to: dir.appendingPathComponent("broken.db"))
        let partial = AntigravityLogReader.scan(lookbackDays: 10, root: dir, now: now)
        expect(partial.events.count == 1 && partial.unreadableFiles == 1, "unreadable database keeps readable records with warning")
        try testT3(home: dir.appendingPathComponent("home"), now: now)
        let grok = Data("""
        {"timestamp":"2026-09-08T17:00:00Z","_meta":{"promptId":"prompt-1","modelUsage":{"grok-test":{"inputTokens":5000,"outputTokens":200,"cacheReadTokens":4000,"cacheCreationTokens":0}}}}
        """.utf8)
        let parsed = GrokLogReader.parse(grok)
        expect(parsed.first?.event.inputTokens == 1000 && parsed.first?.event.cacheReadTokens == 4000, "ACP full prompt is normalized to disjoint buckets")
        let stream = dir.appendingPathComponent("updates.jsonl")
        try (grok + Data([10]) + grok + Data([10])).write(to: stream)
        expect(GrokLogReader.scan(root: dir, now: now).events.count == 1, "repeated Grok prompt totals deduplicated")
        let nextYear = now.addingTimeInterval(400 * 86400)
        expect(AntigravityLogReader.scan(root: dir, now: nextYear).events.isEmpty
            && AntigravityLogReader.scan(lookbackDays: nil, root: dir, now: nextYear).events.count == 1,
               "all-time Antigravity scan includes records outside the normal lookback")
        expect(GrokLogReader.scan(root: dir, now: nextYear).events.isEmpty
            && GrokLogReader.scan(lookbackDays: nil, root: dir, now: nextYear).events.count == 1,
               "all-time Grok scan includes records outside the normal lookback")
        let incomplete = Data(String(decoding: grok, as: UTF8.self).replacingOccurrences(of: "\"promptId\"", with: "\"usageIsIncomplete\":true,\"promptId\"").utf8)
        expect(GrokLogReader.parse(incomplete).isEmpty, "incomplete Grok aggregate never presented as complete cost")
        expect(Pricing.canonicalModelName("claude-opus-4-6-thinking") == "claude-opus-4-6", "Antigravity thinking alias shares base model pricing")
        if let event = record?.event {
            let later = TokenEvent(provider: .antigravity, timestamp: Date(timeIntervalSince1970: 1_798_761_600), model: event.model,
                inputTokens: event.inputTokens, outputTokens: event.outputTokens, cacheCreationTokens: 0, cacheReadTokens: event.cacheReadTokens)
            expect(abs(Pricing.cost(for: later) - 0.0036) < 0.0000001, "Gemini introductory rate ends at documented boundary")
        }
        let desktopHome = dir.appendingPathComponent("desktop-home", isDirectory: true)
        let defaultRoots = AntigravityLogReader.conversationRoots(home: desktopHome, environment: [:])
        expect(defaultRoots.map(\.path) == [
            desktopHome.appendingPathComponent(".gemini/antigravity-cli/conversations").resolvingSymlinksInPath().standardizedFileURL.path,
            desktopHome.appendingPathComponent(".gemini/antigravity/conversations").resolvingSymlinksInPath().standardizedFileURL.path,
        ], "Antigravity default roots include both CLI and desktop app directories")
        let cliRoot = defaultRoots[0]
        let desktopRoot = defaultRoots[1]
        try FileManager.default.createDirectory(at: desktopRoot, withIntermediateDirectories: true)
        let desktopDate = now.addingTimeInterval(-1800)
        let desktopShared = desktopRoot.appendingPathComponent("shared.db")
        createDB(desktopShared, date: desktopDate, id: "", trajectory: "desktop-traj")
        let desktopOnly = AntigravityLogReader.scan(lookbackDays: 10, roots: defaultRoots, now: now)
        expect(desktopOnly.events.count == 1 && desktopOnly.unreadableFiles == 0,
               "missing CLI directory does not block desktop app records")
        try FileManager.default.createDirectory(at: cliRoot, withIntermediateDirectories: true)
        createDB(cliRoot.appendingPathComponent("shared.db"), date: desktopDate, id: "", trajectory: "cli-traj")
        createDB(cliRoot.appendingPathComponent("cli.db"), date: now.addingTimeInterval(-3600), id: "cli-call")
        createDB(desktopRoot.appendingPathComponent("desktop-call.db"), date: now.addingTimeInterval(-1200), id: "desktop-call")
        createDB(desktopRoot.appendingPathComponent("dup.db"), date: now.addingTimeInterval(-3600), id: "cli-call")
        try FileManager.default.copyItem(at: desktopShared, to: cliRoot.appendingPathComponent("desktop-copy.db"))
        let cliOnly = AntigravityLogReader.scan(lookbackDays: 10, root: cliRoot, now: now)
        let combined = AntigravityLogReader.scan(lookbackDays: 10, roots: defaultRoots + [desktopRoot], now: now)
        expect(combined.events.count == 4 && combined.unreadableFiles == 0,
               "CLI and desktop records without message IDs stay distinct across shared filenames while true copies count once")
        let desktopLedgerURL = desktopHome.appendingPathComponent("desktop-ledger.sqlite3")
        let legacyCLI = cliOnly.events.filter { $0.recordID != "trajectory:desktop-traj:0" }.map { event in
            var old = event
            old.recordID = event.recordAliases.first ?? event.recordID
            old.recordAliases = []
            return old
        }
        let desktopLedger = UsageLedger(url: desktopLedgerURL)
        let seeded = desktopLedger.retain(legacyCLI, source: .antigravity, now: now)
        expect(seeded.saveError == nil && legacyCLI.contains { $0.recordID == "shared:0" },
               "seed legacy CLI ledger entry with filename:index ID")
        let persisted = desktopLedger.retain(combined.events, source: .antigravity, now: now)
        expect(persisted.saveError == nil && persisted.events.count == 4,
               "ledger distinguishes CLI and desktop calls sharing filename and row index without recounting copies")
        let olderNoTrajCLI = desktopHome.appendingPathComponent("older-cli", isDirectory: true)
        let olderNoTrajDesktop = desktopHome.appendingPathComponent("older-desktop", isDirectory: true)
        try FileManager.default.createDirectory(at: olderNoTrajCLI, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: olderNoTrajDesktop, withIntermediateDirectories: true)
        createDB(olderNoTrajCLI.appendingPathComponent("shared.db"), date: desktopDate, id: "")
        createDB(olderNoTrajDesktop.appendingPathComponent("shared.db"), date: desktopDate.addingTimeInterval(-60), id: "")
        createDB(olderNoTrajCLI.appendingPathComponent("copied.db"), date: desktopDate.addingTimeInterval(-120), id: "")
        try FileManager.default.copyItem(at: olderNoTrajCLI.appendingPathComponent("copied.db"),
                                         to: olderNoTrajDesktop.appendingPathComponent("copied.db"))
        let olderScan = AntigravityLogReader.scan(lookbackDays: 10, roots: [olderNoTrajCLI, olderNoTrajDesktop], now: now)
        expect(olderScan.events.count == 3 && olderScan.unreadableFiles == 0,
               "older CLI and desktop DBs without trajectory IDs distinguish shared filenames by timestamp while deduplicating copies")
    }
}
