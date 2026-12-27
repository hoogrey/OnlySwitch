import Darwin
import Testing
@testable import AppFeature

struct HideWindowsSwitchTests {
    private func order(_ apps: [pid_t], frontmost: pid_t?, windowOwners: [pid_t]) -> [pid_t] {
        HideWindowsSwitch.frontToBack(apps, processIdentifier: { $0 }, frontmost: frontmost, windowOwners: windowOwners)
    }

    @Test func appsFollowTheirFrontmostWindow() {
        #expect(order([1, 2, 3], frontmost: 3, windowOwners: [3, 1, 3, 2, 1]) == [3, 1, 2])
    }

    @Test func theActiveAppComesFirstEvenWithoutAWindow() {
        #expect(order([1, 2, 3], frontmost: 2, windowOwners: [3, 1]) == [2, 3, 1])
    }

    @Test func appsWithoutAVisibleWindowKeepTheirOrderAtTheEnd() {
        #expect(order([4, 1, 5, 2], frontmost: nil, windowOwners: [2, 1, 99]) == [2, 1, 4, 5])
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct HideWindowsOperationQueueTests {
    @Test func aLaterHideWaitsForThePreviousRestore() async throws {
        let queue = HideWindowsOperationQueue()
        var events: [String] = []
        let (started, start) = AsyncStream<Void>.makeStream()
        let (release, resume) = AsyncStream<Void>.makeStream()
        let (queued, markQueued) = AsyncStream<Void>.makeStream()

        let restore = Task {
            try await queue.run {
                events.append("restore back")
                start.yield()
                for await _ in release { break }
                events.append("restore front")
            }
        }
        for await _ in started { break }
        let hide = Task {
            markQueued.yield()
            try await queue.run { events.append("hide") }
        }
        for await _ in queued { break }
        #expect(events == ["restore back"])
        resume.yield()
        try await restore.value
        try await hide.value
        #expect(events == ["restore back", "restore front", "hide"])
    }

    @Test func cancellingAnAcceptedRestoreFinishesBeforeTheNextHide() async throws {
        let queue = HideWindowsOperationQueue()
        var events: [String] = []
        let (started, start) = AsyncStream<Void>.makeStream()
        let (release, resume) = AsyncStream<Void>.makeStream()
        let (queued, markQueued) = AsyncStream<Void>.makeStream()

        let restore = Task {
            try await queue.run {
                events.append("unhide back")
                start.yield()
                for await _ in release { break }
                try Task.checkCancellation()
                events.append("restore front and clear state")
            }
        }
        for await _ in started { break }
        restore.cancel()
        let hide = Task {
            markQueued.yield()
            try await queue.run { events.append("hide again") }
        }
        for await _ in queued { break }
        #expect(events == ["unhide back"])
        resume.yield()
        try await restore.value
        try await hide.value
        #expect(events == ["unhide back", "restore front and clear state", "hide again"])
    }

    @Test func cancellingAWaitingOperationDoesNotCancelItsPredecessorOrBlockTheNext() async throws {
        let queue = HideWindowsOperationQueue()
        var events: [String] = []
        let (started, start) = AsyncStream<Void>.makeStream()
        let (release, resume) = AsyncStream<Void>.makeStream()
        let (queued, markQueued) = AsyncStream<Void>.makeStream()

        let restore = Task {
            try await queue.run {
                events.append("restore started")
                start.yield()
                for await _ in release { break }
                events.append("restore finished")
            }
        }
        for await _ in started { break }
        let cancelled = Task {
            markQueued.yield()
            try await queue.run { events.append("cancelled hide") }
        }
        for await _ in queued { break }
        cancelled.cancel()
        let next = Task { try await queue.run { events.append("next hide") } }
        resume.yield()
        try await restore.value
        do {
            try await cancelled.value
            Issue.record("The cancelled operation should not run")
        } catch is CancellationError {
        }
        try await next.value
        #expect(events == ["restore started", "restore finished", "next hide"])
    }
}
