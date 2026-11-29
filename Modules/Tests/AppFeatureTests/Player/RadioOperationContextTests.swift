import Foundation
import RemoteCore
import Switches
import Testing
@testable import AppFeature

@MainActor
struct RadioOperationContextTests {
    @Test func scheduledContextSurvivesRouterTaskAndDoesNotLeakToManualRequests() async {
        let control = ContextObservingSwitch()
        let router = RemoteCommandRouter(resolveBuiltIn: { _ in control })
        func request() -> RemoteActionRequest {
            .init(requestID: UUID(), controlID: .init(kind: .builtIn, value: "2"), action: .setState(true))
        }

        let scheduled = await RadioOperationContext.$isScheduled.withValue(true) {
            await router.perform(request())
        }
        let manual = await router.perform(request())

        #expect(scheduled.error == nil)
        #expect(manual.error == nil)
        #expect(control.observed == [true, false])
    }
}

private final class ContextObservingSwitch: SwitchProvider, @unchecked Sendable {
    let type: SwitchType = .darkMode
    weak var delegate: SwitchDelegate?
    var observed: [Bool] = []

    func operateSwitch(isOn: Bool) async throws { observed.append(RadioOperationContext.isScheduled) }
    func currentStatus() async -> Bool { true }
    func currentInfo() async -> String { "" }
    func isVisible() -> Bool { true }
}
