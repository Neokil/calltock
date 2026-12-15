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
final class CallTockAppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let isUITesting = ProcessInfo.processInfo.arguments.contains("--ui-testing")
    private let state = AppState()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem!
    private var errorPanel: NSPanel?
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

        popover.behavior = isUITesting ? .applicationDefined : .transient
        popover.delegate = self
        // Avoid AppKit's window transform animation path, which has appeared in
        // recent crash stacks while its animation objects are being released.
        popover.animates = false
        alertPresenter = ReminderAlertPresenter()

        state.$clockTick.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateStatusItem() }.store(in: &subscriptions)
        state.$errorMessage
            .map { $0 != nil }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] hasError in
                guard let self else { return }
                self.updateStatusItem()
                if !hasError {
                    self.errorPanel?.close()
                } else if self.state.errorMessage != nil {
                    self.presentErrorAlert()
                }
            }
            .store(in: &subscriptions)
        state.$pendingAlert.receive(on: RunLoop.main).sink { [weak self] event in
            guard let self else { return }
            StandardStreamLog.record("Pending reminder changed; present=\(event != nil)")
            if let event { self.alertPresenter.present(event: event, state: self.state) }
            else { self.alertPresenter.dismiss() }
        }.store(in: &subscriptions)
        updateStatusItem()
        if isUITesting {
            StandardStreamLog.record("Showing UI test window")
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-notification") {
                showUITestDocumentWindow()
            } else if !ProcessInfo.processInfo.arguments.contains("--ui-testing-error") {
                DispatchQueue.main.async { [weak self] in self?.togglePopover(nil) }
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

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            StandardStreamLog.record("Popover close requested")
            popover.performClose(sender)
        }
        else {
            errorPanel?.close()
            StandardStreamLog.record("Popover show requested")
            let screen = button.window?.screen ?? NSScreen.main
            let availableHeight = screen?.visibleFrame.height ?? 900
            let maximumHeight = max(1, isUITesting ? availableHeight : availableHeight / 2)
            state.prepareCalendarPopover()
            let content = CalendarPopoverView(state: state, maxHeight: maximumHeight) { [weak self] height in
                self?.popover.contentSize = NSSize(width: 380, height: height)
            }
            popover.contentViewController = NSHostingController(rootView: content)
            popover.contentSize = NSSize(width: 380, height: content.preferredHeight)
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .maxY)
            if let popoverWindow = popover.contentViewController?.view.window {
                popoverWindow.identifier = NSUserInterfaceItemIdentifier("CallTock.Popover")
                if isUITesting, let screen = button.window?.screen ?? NSScreen.main {
                    let anchorInWindow = button.convert(button.bounds, to: nil)
                    let anchorOnScreen = button.window?.convertToScreen(anchorInWindow)
                    let frame = popoverWindow.frame
                    let desiredX = (anchorOnScreen?.midX ?? screen.frame.midX) - frame.width / 2
                    let x = min(max(desiredX, screen.frame.minX + 8), screen.frame.maxX - frame.width - 8)
                    popoverWindow.setFrameOrigin(NSPoint(x: x, y: screen.visibleFrame.maxY - frame.height))
                }
                popoverWindow.makeKey()
            }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        state.calendarPopoverDidClose()
    }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        button.title = state.statusLine
        button.setAccessibilityLabel(state.statusAccessibilityLabel)
        if state.errorMessage != nil {
            button.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "CallTock error")
        } else if !state.isConnected {
            button.image = NSImage(systemSymbolName: "calendar.badge.exclamationmark", accessibilityDescription: "CallTock disconnected")
        } else {
            button.image = NSImage(systemSymbolName: state.isPaused ? "pause.circle" : "clock", accessibilityDescription: "CallTock")
        }
    }

    private func presentErrorAlert() {
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "CallTock"
        panel.isReleasedWhenClosed = false
        let content = NSHostingView(rootView: VStack(alignment: .leading, spacing: 12) {
            Label("CallTock needs attention", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
            Text("Something went wrong. Open the CallTock menu to see the full error and investigate.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("OK") { [weak panel] in panel?.close() }
                    .keyboardShortcut(.cancelAction)
                Button("Show Details") { [weak self, weak panel] in
                    panel?.close()
                    guard let self, !self.popover.isShown else { return }
                    self.togglePopover(nil)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 350))
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        panel.center()
        errorPanel = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        StandardStreamLog.record("Application will terminate")
    }

    func applicationDidResignActive(_ notification: Notification) {
        StandardStreamLog.record("Application resigned active")
        if popover.isShown && !isUITesting {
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
