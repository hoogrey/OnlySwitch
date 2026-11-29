import AppKit
import Extensions
import SwiftUI
import Utilities

private let qrCodeWindowContentSize = NSSize(width: 400, height: 440)

@MainActor
final class QRCodeWindowController: NSWindowController {
    static let shared = QRCodeWindowController()
    static let onlyRemoteQRCodeURL = URL(
        string: "https://raw.githubusercontent.com/jacklandrin/OnlySwitch/main/OnlySwitch/Resource/Ads/OnlyRemoteQRCode.jpeg"
    )!

    private init() {
        let window = QRCodeWindow(
            contentRect: NSRect(origin: .zero, size: qrCodeWindowContentSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = .windowBackgroundColor
        window.hasShadow = true
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(url: URL) {
        guard let window = window as? QRCodeWindow else { return }
        window.contentViewController = NSHostingController(
            rootView: QRCodeView(url: url, close: { [weak self] in self?.close() })
        )
        showWindow(nil)
        window.bringToFront()
        centerWhenPresented(window, contentSize: qrCodeWindowContentSize)
    }
}

@MainActor
final class QRCodeWindow: NSWindow {
    private var observesApplicationDeactivation = false

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    func bringToFront() {
        if !observesApplicationDeactivation {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(applicationDidResignActive),
                name: NSApplication.didResignActiveNotification,
                object: nil
            )
            observesApplicationDeactivation = true
        }
        level = .mainMenu
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }

    override func resignKey() {
        super.resignKey()
        level = .normal
    }

    override func close() {
        level = .normal
        super.close()
    }

    @objc private func applicationDidResignActive() {
        level = .normal
    }
}

@MainActor
private func centerOnCurrentScreen(_ window: NSWindow) {
    let mouseLocation = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { $0.frame.contains(mouseLocation) } ?? NSScreen.main
    guard let screen else { return }

    let frame = window.frame
    window.setFrameOrigin(
        NSPoint(
            x: screen.frame.midX - frame.width / 2,
            y: screen.frame.midY - frame.height / 2
        )
    )
}

@MainActor
private func centerWhenPresented(_ window: NSWindow, contentSize: NSSize) {
    window.setContentSize(contentSize)
    centerOnCurrentScreen(window)
    Task { @MainActor [weak window] in
        guard let window else { return }
        window.setContentSize(contentSize)
        centerOnCurrentScreen(window)
    }
}

private struct QRCodeView: View {
    let url: URL
    let close: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().interpolation(.none).scaledToFit()
                } else if phase.error != nil {
                    Image(systemName: "qrcode").font(.system(size: 140)).foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
            .frame(width: 260, height: 260)

            VStack(spacing: 6) {
                Text("Download OnlyRemote on the App Store".localized())
                    .font(.headline)
                Text("Control OnlySwitch from your iPhone or iPad".localized())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.headline.weight(.semibold))
                    .padding(8)
                    .background(.regularMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .padding(16)
            .accessibilityLabel("Close".localized())
        }
        .frame(width: 400, height: 440)
        .appKitWindowDrag()
    }
}
