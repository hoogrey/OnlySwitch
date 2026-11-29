import OSLog
import Extensions
import Foundation

struct DockPreviewDiagnosticDeduplicator<Value: Equatable> {
    private var last: Value?

    mutating func accepts(_ value: Value) -> Bool {
        guard last != value else { return false }
        last = value
        return true
    }

    mutating func reset() { last = nil }
}

@MainActor
struct DockPreviewDiagnostics {
    private var stages = DockPreviewDiagnosticDeduplicator<String>()

    mutating func reset() { stages.reset() }

    mutating func stage(_ value: String) {
        guard stages.accepts(value) else { return }
        Logger.dockPreview.info("dock hit stage=\(value, privacy: .public)")
    }

    func authorization(_ status: DockPreviewAuthorization) {
        Logger.dockPreview.info("authorization accessibility=\(status.accessibility) screenRecording=\(status.screenRecording)")
    }

    func hover(_ event: DockHoverEvent?) {
        guard let event else {
            Logger.dockPreview.info("hover ended")
            return
        }
        Logger.dockPreview.info("hover pid=\(event.pid, privacy: .private) settled=\(event.isSettled)")
    }

    static func target(_ bundleIdentifier: String?) -> String {
        switch bundleIdentifier {
        case "com.google.Chrome": "chrome"
        case "com.microsoft.edgemac": "edge"
        case "com.tencent.qq": "qq"
        case "com.tencent.xinWeChat": "wechat"
        case "com.tomatodo.app": "tomato"
        default: "other"
        }
    }

    func windows(
        pid: pid_t, target: String, total: Int, owned: Int, layered: Int,
        sized: Int, titled: Int, eligible: Int, axCount: Int, matched: Int, axRaw: Int, axMissing: Int, axOther: Int, axFrames: Int
    ) {
        Logger.dockPreview.info(
            "windows target=\(target, privacy: .public) pid=\(pid, privacy: .private) total=\(total) owned=\(owned) layer=\(layered) size=\(sized) title=\(titled) eligible=\(eligible) ax=\(axCount) matched=\(matched) axRaw=\(axRaw) axMissing=\(axMissing) axOther=\(axOther) axFrames=\(axFrames)"
        )
    }
}
