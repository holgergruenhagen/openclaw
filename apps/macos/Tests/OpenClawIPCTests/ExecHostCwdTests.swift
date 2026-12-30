import Darwin
import Foundation
import OpenClawKit
import Testing
@testable import OpenClaw

struct ExecHostCwdTests {
    @Test(.execApprovalsStateIsolated, arguments: ["/tmp", "/private/tmp"])
    func `native full execution uses the physical temporary directory`(cwd: String) async throws {
        try await ExecApprovalsSocketTestSupport.seedPolicy(
            ExecApprovalsFile(version: 1, defaults: ExecApprovalsDefaults(security: .full, ask: .off)),
            in: ExecApprovalsStore.stateDirURL())
        let response = await ExecHostExecutor.handle(ExecHostRequest(
            command: ["/bin/pwd", "-P"],
            cwd: cwd,
            timeoutMs: 2000))
        #expect(response.ok)
        #expect(response.payload?.success == true)
        #expect(response.payload?.stdout == "/private/tmp\n")

        let cwdSnapshot = try #require(ExecCommandResolution.captureApprovalCwdSnapshot(cwd))
        #expect(cwdSnapshot.path == "/private/tmp")
        #expect(ExecCommandResolution.revalidateApprovalCwdSnapshot(cwdSnapshot))
        let patterns = ExecCommandResolution.resolveAllowAlwaysPatterns(
            command: ["/bin/pwd", "-P"], cwd: cwd, env: nil)
        let resolution = try #require(ExecCommandResolution.resolve(
            command: ["/bin/pwd", "-P"], cwd: cwdSnapshot.path, env: nil))
        let pattern = try #require(patterns.first)
        #expect(ExecAllowlistMatcher.match(
            entries: [ExecAllowlistEntry(pattern: pattern.pattern, argPattern: pattern.argPattern)],
            resolution: resolution) != nil)
    }

    @Test(.execApprovalsStateIsolated) func `native missing cwd reports a directory error without requesting approval`() async {
        let cwd = "/tmp/openclaw-missing-cwd-\(UUID().uuidString)"
        let response = await ExecHostExecutor.handle(ExecHostRequest(
            command: ["/bin/pwd"], cwd: cwd, timeoutMs: 2000))
        #expect(!response.ok)
        #expect(response.error?.reason == "cwd-unavailable")
        #expect(response.error?.message == "Working directory does not exist, is inaccessible, or is not a directory.")
        #expect(ExecCommandResolution.captureApprovalCwdSnapshot(cwd) == nil)
    }

    @Test func `both policy helpers share the response window with the prompt`() {
        let received = ContinuousClock.now
        let budget = ExecHostApprovalBudget(commandTimeoutMs: 5000, received: received)
        let read = ExecHostApprovalBudget.readOwnerWaitMs
        // Read wait, two helper runs, the full prompt and the reply fit the 20 s window.
        #expect(read == 2000)
        #expect(read + 1000 + execApprovalsSocketTimeoutMs + 1000 + 1000 == 20000)
        // Without a prompt the commit helper may wait for almost the whole window.
        #expect(budget.commitOwnerWaitMs(at: received + .seconds(3)) == 15000)
        // A click at the end of the prompt leaves no wait but still commits.
        #expect(budget.commitOwnerWaitMs(at: received + .seconds(18)) == 0)
        // Once only the reply fits, nothing may start.
        #expect(budget.commitOwnerWaitMs(at: received + .seconds(19)) == nil)
        #expect(!budget.canStart(at: received + .seconds(19)))
        // Without a command time limit the caller keeps waiting: never refuse, keep the short wait.
        for timeoutMs in [nil, 0] {
            let unbounded = ExecHostApprovalBudget(commandTimeoutMs: timeoutMs, received: received)
            #expect(unbounded.commitOwnerWaitMs(at: received + .seconds(3)) == 15000)
            #expect(unbounded.commitOwnerWaitMs(at: received + .seconds(60)) == read)
            #expect(unbounded.canStart(at: received + .seconds(60)))
        }
    }

    @Test func `cwd snapshot refuses files symlink loops and inaccessible paths`() throws {
        let root = temporaryDirectoryForTests().appendingPathComponent("openclaw-cwd-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("file")
        try Data().write(to: file)
        #expect(ExecCommandResolution.captureApprovalCwdSnapshot(file.path) == nil)
        let loop = root.appendingPathComponent("loop")
        try FileManager.default.createSymbolicLink(atPath: loop.path, withDestinationPath: loop.path)
        #expect(ExecCommandResolution.captureApprovalCwdSnapshot(loop.path) == nil)
        #expect(ExecCommandResolution.captureApprovalCwdSnapshot("/tmp\0/ignored") == nil)
        let inaccessible = root.appendingPathComponent("locked")
        let child = inaccessible.appendingPathComponent("child")
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: inaccessible.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: inaccessible.path) }
        #expect(ExecCommandResolution.captureApprovalCwdSnapshot(child.path) == nil)
    }
}
