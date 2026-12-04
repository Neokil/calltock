import AppKit
import Combine
import SwiftUI

@main
@MainActor
enum CallTockMain {
    private static var retainedDelegate: CallTockAppDelegate?

    static func main() {
        let debugLoggingEnabled = UserDefaults.standard.object(forKey: "debugLoggingEnabled") as? Bool ?? true
        StandardStreamLog.setEnabled(debugLoggingEnabled)
        let application = NSApplication.shared
        let delegate = CallTockAppDelegate()
        retainedDelegate = delegate
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}

@MainActor
final class CallTockAppDelegate: NSObject, NSApplicationDelegate {
    private let state = AppState()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem!
    private var subscriptions = Set<AnyCancellable>()
    private var alertPresenter: ReminderAlertPresenter!

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "clock", accessibilityDescription: "CallTock")
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.setAccessibilityLabel(state.statusAccessibilityLabel)
        }

        popover.behavior = .transient
        popover.animates = true
        alertPresenter = ReminderAlertPresenter()

        state.$clockTick.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateStatusItem() }.store(in: &subscriptions)
        state.$pendingAlert.receive(on: RunLoop.main).sink { [weak self] event in
            guard let self else { return }
            if let event { self.alertPresenter.present(event: event, state: self.state) }
            else { self.alertPresenter.dismiss() }
        }.store(in: &subscriptions)
        updateStatusItem()
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown { popover.performClose(sender) }
        else {
            let screen = button.window?.screen ?? NSScreen.main
            let maximumHeight = max(1, (screen?.visibleFrame.height ?? 900) / 2)
            let content = CalendarPopoverView(state: state, maxHeight: maximumHeight) { [weak self] height in
                self?.popover.contentSize = NSSize(width: 380, height: height)
            }
            popover.contentViewController = NSHostingController(rootView: content)
            popover.contentSize = NSSize(width: 380, height: content.preferredHeight)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        button.title = state.statusLine
        button.setAccessibilityLabel(state.statusAccessibilityLabel)
        if !state.isConnected {
            button.image = NSImage(systemSymbolName: "calendar.badge.exclamationmark", accessibilityDescription: "CallTock disconnected")
        } else {
            button.image = NSImage(systemSymbolName: state.isPaused ? "pause.circle" : "clock", accessibilityDescription: "CallTock")
        }
    }
}

@MainActor
final class ReminderAlertPresenter {
    private var windows: [NSWindow] = []
    private var eventID: String?

    func present(event: CalendarEvent, state: AppState) {
        guard eventID != event.id else { return }
        dismiss()
        eventID = event.id
        for screen in NSScreen.screens {
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.isOpaque = false
            window.backgroundColor = NSColor(calibratedWhite: 0.035, alpha: 0.98)
            window.hasShadow = false
            window.ignoresMouseEvents = false
            window.contentView = NSHostingView(rootView: MeetingReminderView(event: event, state: state))
            window.makeKeyAndOrderFront(nil)
            windows.append(window)
        }
        if state.playSound, let sound = NSSound(named: NSSound.Name("Glass")) { sound.play() }
        NSApp.activate(ignoringOtherApps: true)
    }

    func dismiss() {
        windows.forEach { $0.orderOut(nil); $0.close() }
        windows.removeAll()
        eventID = nil
    }
}
