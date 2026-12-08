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
        let isUITesting = ProcessInfo.processInfo.arguments.contains("--ui-testing")
        StandardStreamLog.record("Process started; debug logging enabled=\(debugLoggingEnabled); UI testing=\(isUITesting)")
        let application = NSApplication.shared
        let delegate = CallTockAppDelegate()
        retainedDelegate = delegate
        application.delegate = delegate
        application.setActivationPolicy(
            isUITesting ? .regular : .accessory
        )
        application.run()
    }
}

@MainActor
final class CallTockAppDelegate: NSObject, NSApplicationDelegate {
    private let state = AppState()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem!
    private var uiTestWindow: NSWindow?
    private var uiTestDocumentWindow: NSWindow?
    private var subscriptions = Set<AnyCancellable>()
    private var alertPresenter: ReminderAlertPresenter!

    func applicationDidFinishLaunching(_ notification: Notification) {
        StandardStreamLog.record("Application finished launching")
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "clock", accessibilityDescription: "CallTock")
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.setAccessibilityLabel(state.statusAccessibilityLabel)
        }

        popover.behavior = .transient
        // Avoid AppKit's window transform animation path, which has appeared in
        // recent crash stacks while its animation objects are being released.
        popover.animates = false
        alertPresenter = ReminderAlertPresenter()

        state.$clockTick.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateStatusItem() }.store(in: &subscriptions)
        state.$pendingAlert.receive(on: RunLoop.main).sink { [weak self] event in
            guard let self else { return }
            StandardStreamLog.record("Pending reminder changed; present=\(event != nil)")
            if let event { self.alertPresenter.present(event: event, state: self.state) }
            else { self.alertPresenter.dismiss() }
        }.store(in: &subscriptions)
        updateStatusItem()
        if ProcessInfo.processInfo.arguments.contains("--ui-testing") {
            StandardStreamLog.record("Showing UI test window")
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-notification") {
                showUITestDocumentWindow()
            } else {
                showUITestWindow()
            }
        }
    }

    private func showUITestDocumentWindow() {
        NSApp.setActivationPolicy(.regular)
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let documentWindow = NSWindow(
            contentRect: screenFrame.insetBy(dx: 42, dy: 38),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        documentWindow.identifier = NSUserInterfaceItemIdentifier("CallTock.UITestDocument")
        documentWindow.title = "Weekly planning — Notes"
        documentWindow.isReleasedWhenClosed = false

        let scrollView = NSScrollView(frame: NSRect(origin: .zero, size: documentWindow.contentLayoutRect.size))
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = true
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: scrollView.contentSize.width, height: scrollView.contentSize.height))
        textView.string = """
        Weekly planning
        Tuesday, December 8

        Agenda

        1. Review this week’s priorities
        2. Confirm project owners and milestones
        3. Leave focus time for the team

        Notes

        Keep the schedule realistic and leave room for questions.
        """
        textView.font = .systemFont(ofSize: 15)
        textView.textContainerInset = NSSize(width: 56, height: 42)
        textView.isEditable = false
        textView.isSelectable = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        scrollView.documentView = textView
        documentWindow.contentView = scrollView
        documentWindow.center()
        uiTestDocumentWindow = documentWindow
        NSApp.activate(ignoringOtherApps: true)
        documentWindow.makeKeyAndOrderFront(nil)
        StandardStreamLog.record("Showing UI test notes document behind the reminder")
    }

    private func showUITestWindow() {
        NSApp.setActivationPolicy(.regular)
        let screen = NSScreen.main
        let maximumHeight = max(1, screen?.visibleFrame.height ?? 900)
        var window: NSWindow?
        let content = CalendarPopoverView(state: state, maxHeight: maximumHeight) { height in
            window?.setContentSize(NSSize(width: 380, height: height))
        }
        let testWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: content.preferredHeight),
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        testWindow.identifier = NSUserInterfaceItemIdentifier("CallTock.UITestPopover")
        testWindow.title = "CallTock"
        testWindow.titleVisibility = .hidden
        testWindow.titlebarAppearsTransparent = true
        testWindow.standardWindowButton(.closeButton)?.isHidden = true
        testWindow.standardWindowButton(.miniaturizeButton)?.isHidden = true
        testWindow.standardWindowButton(.zoomButton)?.isHidden = true
        testWindow.isReleasedWhenClosed = false
        testWindow.isOpaque = false
        testWindow.backgroundColor = .clear
        testWindow.hasShadow = true
        testWindow.contentViewController = NSHostingController(rootView: content)
        testWindow.center()
        uiTestWindow = testWindow
        window = testWindow
        NSApp.activate(ignoringOtherApps: true)
        testWindow.makeKeyAndOrderFront(nil)
        StandardStreamLog.record("UI test window visible=\(testWindow.isVisible); policy=\(NSApp.activationPolicy().rawValue)")
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            StandardStreamLog.record("Popover close requested")
            popover.performClose(sender)
        }
        else {
            StandardStreamLog.record("Popover show requested")
            let screen = button.window?.screen ?? NSScreen.main
            let maximumHeight = max(1, (screen?.visibleFrame.height ?? 900) / 2)
            let content = CalendarPopoverView(state: state, maxHeight: maximumHeight) { [weak self] height in
                self?.popover.contentSize = NSSize(width: 380, height: height)
            }
            popover.contentViewController = NSHostingController(rootView: content)
            popover.contentSize = NSSize(width: 380, height: content.preferredHeight)
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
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

    func applicationWillTerminate(_ notification: Notification) {
        StandardStreamLog.record("Application will terminate")
    }

    func applicationDidResignActive(_ notification: Notification) {
        StandardStreamLog.record("Application resigned active")
        if popover.isShown {
            StandardStreamLog.record("Closing popover after app lost focus")
            popover.performClose(nil)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        StandardStreamLog.record("Application became active")
    }
}

@MainActor
final class ReminderAlertPresenter {
    private var windows: [NSWindow] = []
    private var eventID: String?
    private var closeObserver: NSObjectProtocol?

    init() {
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let window = notification.object as? NSWindow,
                  self?.windows.contains(where: { $0 === window }) == true else { return }
            StandardStreamLog.record("Reminder window will close")
        }
    }

    deinit {
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
    }

    func present(event: CalendarEvent, state: AppState) {
        guard eventID != event.id else {
            StandardStreamLog.record("Reminder already presented; ignoring duplicate update")
            return
        }
        dismiss()
        eventID = event.id
        let screens = NSScreen.screens
        StandardStreamLog.record("Presenting reminder on \(screens.count) display(s)")
        for (index, screen) in screens.enumerated() {
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
            window.identifier = NSUserInterfaceItemIdentifier("CallTock.Reminder.\(index)")
            window.isReleasedWhenClosed = false
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.isOpaque = false
            window.backgroundColor = .clear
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
        guard !windows.isEmpty else {
            eventID = nil
            return
        }
        StandardStreamLog.record("Dismissing \(windows.count) reminder window(s)")
        windows.forEach { $0.close() }
        windows.removeAll()
        eventID = nil
    }
}
