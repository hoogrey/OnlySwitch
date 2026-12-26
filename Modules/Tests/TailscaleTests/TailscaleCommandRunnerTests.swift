#if os(macOS)
import Darwin
import Foundation
import Testing
@testable import Tailscale

@Suite(.timeLimit(.minutes(1)))
struct TailscaleCommandRunnerTests {
    @Test func forcesCLIModeForTheChild() async throws {
        let environment = ProcessInfo.processInfo.environment
        let home = try #require(environment["HOME"])
        let fixture = try TailscaleProcessFixture(script: #"""
        printf '%s' "${TAILSCALE_BE_CLI-unset}"
        printf '%s' "$HOME" >&2
        """#)
        defer { fixture.remove() }

        let result = try await TailscaleCommandRunner.run(executable: fixture.executable, arguments: [], timeout: .seconds(2))
        #expect(result.exitCode == 0)
        #expect(result.stdout == "1")
        #expect(result.stderr == home)
        #expect(ProcessInfo.processInfo.environment["TAILSCALE_BE_CLI"] == environment["TAILSCALE_BE_CLI"])
    }

    @Test func argumentsReachTheChildLiterally() async throws {
        let fixture = try TailscaleProcessFixture(script: #"printf '%s' "$1""#)
        defer { fixture.remove() }
        let literal = "account; echo injected $(pwd)"
        let result = try await TailscaleCommandRunner.run(executable: fixture.executable, arguments: [literal], timeout: .seconds(2))
        #expect(result.exitCode == 0)
        #expect(result.stdout == literal)
    }

    /// The macOS Tailscale binary is both GUI and CLI; launched from a GUI app
    /// it only behaves as the CLI when TAILSCALE_BE_CLI is set (issue #244).
    @Test func childRunsInCLIModeAndInheritsTheEnvironment() async throws {
        let home = try #require(ProcessInfo.processInfo.environment["HOME"])
        let fixture = try TailscaleProcessFixture(script: #"printf 'cli=%s\nhome=%s' "$TAILSCALE_BE_CLI" "$(/usr/bin/printenv HOME)""#)
        defer { fixture.remove() }
        let result = try await TailscaleCommandRunner.run(executable: fixture.executable, arguments: [], timeout: .seconds(2))
        #expect(result.exitCode == 0)
        #expect(result.stdout == "cli=1\nhome=\(home)")
    }

    @Test func stdoutAndStderrAreDrainedConcurrently() async throws {
        let fixture = try TailscaleProcessFixture(script: #"""
        i=0
        while [ "$i" -lt 10000 ]; do
            printf 'stdout-data\n'
            printf 'stderr-data\n' >&2
            i=$((i + 1))
        done
        """#)
        defer { fixture.remove() }
        let result = try await TailscaleCommandRunner.run(executable: fixture.executable, arguments: [], timeout: .seconds(5))
        #expect(result.stdout.utf8.count == 120_000)
        #expect(result.stderr.utf8.count == 120_000)
    }

    @Test func outputLimitStopsTheOwnedProcess() async throws {
        let fixture = try TailscaleProcessFixture(script: #"while :; do printf '0123456789012345678901234567890123456789012345678901234567890123456789\n'; done"#)
        defer { fixture.remove() }
        await #expect(throws: TailscaleError.outputLimit) {
            try await TailscaleCommandRunner.run(executable: fixture.executable, arguments: [], timeout: .seconds(5))
        }
    }

    @Test(arguments: [false, true])
    func pingCompletesAfterFragmentedPongAndReapsTheCLI(ignoresTermination: Bool) async throws {
        let fixture = try TailscaleProcessFixture(script: (ignoresTermination ? "trap '' TERM\n" : "") + #"""
        printf '%s\n' "$$" >&2
        printf 'pong from peer via DERP(sfo) in '
        /bin/sleep 0.1
        printf '2.821s\n'
        exec /bin/sleep 5
        """#)
        defer { fixture.remove() }
        // Time the post-pong wait independently of process launch and scheduling.
        let (arrivals, timestamps) = AsyncStream<ContinuousClock.Instant>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let result = try await TailscaleCommandRunner.run(
            executable: fixture.executable,
            arguments: ["ping", "--c", "1", "--timeout", "3s", "--until-direct=false", "100.1.2.3"],
            timeout: .seconds(3)
        ) { _ in timestamps.yield(.now) }
        let finished = ContinuousClock.now
        timestamps.finish()
        let lastOutput = await arrivals.first { _ in true }
        let delivered = try #require(lastOutput)
        #expect(delivered.duration(to: finished) < .milliseconds(900))
        let child = try #require(Int32(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)))
        defer { if kill(child, 0) == 0 { kill(child, SIGKILL) } }
        #expect(result.exitCode == (ignoresTermination ? SIGKILL : SIGTERM))
        #expect(result.stdout == "pong from peer via DERP(sfo) in 2.821s\n")
        #expect(TailscaleCLI.decodePing(result.stdout) == .init(route: .relay, latency: "2.821s", relayRegion: "sfo"))
        #expect(kill(child, 0) == -1, "The CLI must be reaped before the runner returns")
    }

    @Test func cancellationAfterPongReapsTheCLI() async throws {
        let fixture = try TailscaleProcessFixture(script: #"""
        printf '%s\npong from peer via DERP(sfo) in 2.821s\n' "$$"
        exec /bin/sleep 5
        """#)
        defer { fixture.remove() }
        let (stream, signal) = AsyncStream<String>.makeStream()
        let gate = PongOutputGate(signal: signal)
        let task = Task {
            defer { signal.finish() }
            return try await TailscaleCommandRunner.run(
                executable: fixture.executable,
                arguments: ["ping", "--c", "1", "--timeout", "3s", "--until-direct=false", "100.1.2.3"],
                timeout: .seconds(5), onOutput: { gate.receive($0) }
            )
        }
        defer { task.cancel(); gate.release(); signal.finish() }
        var captured = ""
        for await output in stream { captured = output; break }
        let child = try #require(captured.split(whereSeparator: \.isNewline).compactMap { Int32($0) }.first)
        defer { if kill(child, 0) == 0 { kill(child, SIGKILL) } }
        task.cancel()
        gate.release()
        do {
            _ = try await task.value
            Issue.record("Cancellation after a pong must win over early completion")
        } catch is CancellationError {
            #expect(kill(child, 0) == -1, "Cancellation must reap the CLI before returning")
        } catch {
            Issue.record("Expected cancellation, got \(error)")
        }
    }

    @Test(arguments: [
        "printf 'pong from peer via DERP(sfo) in 2.821s'",
        "printf 'pong from peer via DERP(sfo) in invalid\\n'"
    ])
    func incompleteOrInvalidPongDoesNotCompletePing(output: String) async throws {
        let fixture = try TailscaleProcessFixture(script: output + "\nexec /bin/sleep 5")
        defer { fixture.remove() }
        await #expect(throws: TailscaleError.timedOut) {
            try await TailscaleCommandRunner.run(
                executable: fixture.executable,
                arguments: ["ping", "--c", "1", "--timeout", "3s", "--until-direct=false", "100.1.2.3"],
                timeout: .seconds(1)
            )
        }
    }

    @Test(arguments: [
        ["status", "--json"],
        ["ping", "--c", "2", "--timeout", "3s", "--until-direct=false", "100.1.2.3"],
        ["ping", "--c", "1", "--timeout", "3s", "--until-direct=false", "not-an-address"]
    ])
    func pongOutputDoesNotCompleteOtherCommands(arguments: [String]) async throws {
        let fixture = try TailscaleProcessFixture(script: #"""
        printf 'pong from peer via DERP(sfo) in 2.821s\n'
        exec /bin/sleep 5
        """#)
        defer { fixture.remove() }
        await #expect(throws: TailscaleError.timedOut) {
            try await TailscaleCommandRunner.run(executable: fixture.executable, arguments: arguments, timeout: .seconds(1))
        }
    }

    @Test func timeoutTerminatesAChildThatDoesNotExit() async throws {
        let fixture = try TailscaleProcessFixture(script: "while :; do :; done")
        defer { fixture.remove() }
        await #expect(throws: TailscaleError.timedOut) {
            try await TailscaleCommandRunner.run(executable: fixture.executable, arguments: [], timeout: .milliseconds(100))
        }
    }

    @Test func timeoutIncludesPipeDrainAfterAWrapperExits() async throws {
        let fixture = try TailscaleProcessFixture(script: #"sleep 5 & printf '%s\n' "$!"; exit 0"#)
        defer { fixture.remove() }
        let (stream, signal) = AsyncStream<String>.makeStream()
        let began = ContinuousClock.now
        await #expect(throws: TailscaleError.timedOut) {
            try await TailscaleCommandRunner.run(executable: fixture.executable, arguments: [], timeout: .seconds(1), onOutput: { signal.yield($0) })
        }
        signal.finish()
        var output = ""
        for await chunk in stream { output += chunk }
        let child = try #require(Int32(output.trimmingCharacters(in: .whitespacesAndNewlines)))
        defer { if kill(child, 0) == 0 { kill(child, SIGKILL) } }
        #expect(began.duration(to: .now) < .seconds(3), "Timeout includes inherited pipe draining, rather than waiting for the 5-second descendant")
        // A grandchild is reaped by launchd after group termination; wait only
        // for that OS acknowledgement, without leaving a fixture process alive.
        let deadline = ContinuousClock.now.advanced(by: .seconds(1))
        while kill(child, 0) == 0, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(kill(child, 0) == -1, "Cancellation must terminate the owned process group, not just close its pipes")
    }

    @Test func streamedLoginOutputArrivesBeforeProcessExitAndCancellationReapsChild() async throws {
        let fixture = try TailscaleProcessFixture(script: #"""
        printf '%s\n' "$$"
        printf 'https://login.tailscale.com/a/test-token\n' >&2
        while :; do :; done
        """#)
        defer { fixture.remove() }
        let (stream, continuation) = AsyncStream<String>.makeStream()
        let task = Task {
            try await TailscaleCommandRunner.run(executable: fixture.executable, arguments: [], timeout: .seconds(5)) {
                continuation.yield($0)
            }
        }
        defer { task.cancel(); continuation.finish() }
        var output = ""
        var pid: Int32?
        for await chunk in stream {
            output += chunk
            pid = output.split(whereSeparator: \.isNewline).compactMap { Int32($0) }.first
            if pid != nil, output.contains("https://login.tailscale.com/a/test-token") { break }
        }
        let child = try #require(pid)
        #expect(kill(child, 0) == 0, "Output must be delivered while the owned child is still running")
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("A cancelled command must throw CancellationError")
        } catch is CancellationError {
            #expect(kill(child, 0) == -1, "The command must reap its owned child before returning cancellation")
        }
    }
}
// Keep the output callback open until the test cancels, so early completion cannot
// race ahead of cancellation even if the test task is delayed by the scheduler.
private final class PongOutputGate: @unchecked Sendable {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private let signal: AsyncStream<String>.Continuation
    private var output = ""
    private var signaled = false

    init(signal: AsyncStream<String>.Continuation) { self.signal = signal }
    func receive(_ chunk: String) {
        let completed: String? = lock.withLock {
            output += chunk
            guard !signaled, output.contains("pong from peer via DERP(sfo) in 2.821s\n") else { return nil }
            signaled = true
            return output
        }
        if let completed {
            signal.yield(completed)
            _ = semaphore.wait(timeout: .now() + 5)
        }
    }
    func release() { semaphore.signal() }
}
#endif
