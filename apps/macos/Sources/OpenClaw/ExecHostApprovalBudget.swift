/// Shares the exec host response window between both policy helpers and the prompt.
struct ExecHostApprovalBudget {
    /// Mirrors EXEC_HOST_RESPONSE_GRACE_MS: what callers allow beyond the command's own runtime.
    private static let responseWindowMs = 20000
    private static let helperRunMs = 1000
    private static let replyMs = 1000
    /// Leaves room for the full prompt, both helper runs and the reply.
    static let readOwnerWaitMs =
        responseWindowMs - execApprovalsSocketTimeoutMs - 2 * helperRunMs - replyMs

    private let deadline: ContinuousClock.Instant

    init(received: ContinuousClock.Instant = .now) {
        self.deadline = received + .milliseconds(Self.responseWindowMs)
    }

    /// The caller can no longer receive the result of a command started after this point.
    func canStart(at now: ContinuousClock.Instant = .now) -> Bool {
        now.duration(to: self.deadline) > .milliseconds(Self.replyMs)
    }

    /// How long the commit helper may still wait for ownership; nil when nothing may start anymore.
    func commitOwnerWaitMs(at now: ContinuousClock.Instant = .now) -> Int? {
        guard self.canStart(at: now) else { return nil }
        let spare = now.duration(to: self.deadline) - .milliseconds(Self.replyMs + Self.helperRunMs)
        return max(0, Int(spare / .milliseconds(1)))
    }
}
