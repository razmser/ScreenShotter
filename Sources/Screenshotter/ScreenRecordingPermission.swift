import AppKit
import ScreenCaptureKit
import SwiftUI

enum ScreenRecordingPermission {
    static let bundleIdentifier = "com.razmser.screenshotter"
    /// Makes the app only answer, by its exit status, whether it may capture the screen (see `isGrantedNow`).
    static let checkArgument = "--check-screen-recording-permission"
    /// Marks an app that was restarted to use the permission, so that it doesn't restart for it again.
    static let restartedArgument = "--restarted-with-permission"

    // MARK: Request at launch

    /// Asks for the permission while the app waits for it (see `PermissionRequestView`).
    private static var requestWindow: NSWindow?
    private static var request = PermissionRequest()
    /// Starts the app. Set while it waits for the permission.
    private static var start: (@MainActor () -> Void)?
    /// Whether System Settings was running when the app last looked. The request makes way for it.
    private static var settingsWereOpen = false
    /// Whether macOS may have its own prompt up, which the request must not join.
    private static var macOSIsAsking = false

    /// Runs `start` once the app may capture the screen. It can't work before that, so until then
    /// its only window is the permission request. macOS keeps telling a running app what it told it
    /// at launch, so the app looks for the permission from fresh processes and restarts to use it.
    /// The overrides let tests stand in for macOS.
    static func whenGranted(isGranted: @escaping @MainActor () -> Bool = { CGPreflightScreenCaptureAccess() },
                            isGrantedNow: @escaping @MainActor () async -> Bool = isGrantedNow,
                            settingsAreOpen: @escaping @MainActor () -> Bool = systemSettingsAreOpen,
                            settingsInFront: @escaping @MainActor () -> Bool = systemSettingsInFront,
                            checkingEvery interval: Duration = .seconds(1),
                            checksAfterSettings: Int = 30,
                            restart: @escaping @MainActor () async -> Bool = restart,
                            _ start: @escaping @MainActor () -> Void) {
        guard !isGranted() else { return start() }
        request = PermissionRequest()
        let window = NSWindow(contentViewController: NSHostingController(rootView: PermissionRequestView(request: request)))
        // Not shown, but it is what VoiceOver and window lists call the window.
        window.title = "ScreenShotter"
        window.styleMask = [.titled, .fullSizeContentView]
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        // Like an alert, it mustn't open unseen behind other windows.
        window.level = .modalPanel
        window.center()
        requestWindow = window
        self.start = start
        settingsWereOpen = settingsAreOpen()
        showRequest()
        Task {
            var settingsWereInFront = settingsInFront(), checksLeft = 0
            while true {
                try? await Task.sleep(for: interval)
                let settingsAreOpen = settingsAreOpen(), settingsAreInFront = settingsInFront()
                // The permission is granted in System Settings, so the app looks for it while the user
                // is there, for a while after they leave, as it can arrive just then, and once after
                // System Settings quits. Every look launches the app, so it doesn't go on looking while
                // System Settings just sits in the background.
                checksLeft = settingsAreInFront ? checksAfterSettings : checksLeft - 1
                let userMayBeGranting = checksLeft >= 0 || settingsWereOpen && !settingsAreOpen
                let granted = userMayBeGranting ? await isGrantedNow() : false
                // macOS may have told the app meanwhile that it is allowed (see `handOff`).
                guard requestWindow === window else { return }
                if granted { break }
                // The request makes way for System Settings when it opens or comes to the front,
                // however that came about, and comes back when it closes without the app allowed,
                // which would leave nothing on screen.
                if settingsAreOpen && !settingsWereOpen || settingsAreInFront && !settingsWereInFront {
                    window.orderOut(nil)
                }
                if settingsWereOpen && !settingsAreOpen { showRequestIfHidden() }
                (settingsWereOpen, settingsWereInFront) = (settingsAreOpen, settingsAreInFront)
            }
            window.orderOut(nil)
            if await restart() { return }
            // The app can't restart, so it starts as it is, if macOS lets this process capture the
            // screen by now. Otherwise only the user can help, by opening the app again.
            if isGranted() { return startHere() }
            request.needsReopening = true
            showRequest()
        }
    }

    /// Ends the wait in this process, for when macOS lets it capture the screen.
    static func startHere() {
        requestWindow?.close()
        requestWindow = nil
        start?()
        start = nil
    }

    /// Brings the permission request forward, unless macOS is asking in a prompt of its own.
    /// False once the app has started.
    @discardableResult
    static func showRequest() -> Bool {
        guard let requestWindow else { return false }
        guard !macOSIsAsking else { return true }
        NSApp.activate()
        requestWindow.makeKeyAndOrderFront(nil)
        return true
    }

    private static func showRequestIfHidden() {
        if requestWindow?.isVisible == false { showRequest() }
    }

    /// The user allowed asking macOS, so the request gets out of its way.
    static func ask() {
        request.asked = true
        requestWindow?.orderOut(nil)
        Task { await handOff() }
    }

    /// The user is off to System Settings, so the request gets out of the way. macOS has been asked
    /// and won't prompt again, so this is the hand-off without the asking.
    static func openSettingsFromRequest() {
        requestWindow?.orderOut(nil)
        Task { await handOff(ask: { false }, promptWait: .zero) }
    }

    /// Asks macOS for the permission and follows what it does, to keep one thing on screen at a time.
    /// macOS asks in a prompt of its own, but only the first time, and doesn't say whether it did: with
    /// no prompt, this opens System Settings instead. Either way the user should end up in System
    /// Settings. If they don't, as after Deny in the prompt, nothing is left on screen, so the request
    /// comes back. The overrides let tests stand in for macOS.
    static func handOff(ask: @MainActor () -> Bool = requestAccess,
                        promptCount: @MainActor () -> Int = systemPromptCount,
                        settingsAreOpen: @MainActor () -> Bool = systemSettingsAreOpen,
                        settingsInFront: @MainActor () -> Bool = systemSettingsInFront,
                        openSettings: @MainActor () -> Void = openSettings,
                        comeBack: @MainActor () -> Void = showRequestIfHidden,
                        start: @MainActor () -> Void = startHere,
                        promptWait: Duration = .seconds(1),
                        settingsWait: Duration = .seconds(3)) async {
        let prompts = promptCount(), settingsWereAlreadyOpen = settingsAreOpen()
        // macOS says that this very process is allowed, so there is nothing to wait for.
        guard !ask() else { return start() }
        macOSIsAsking = true
        var deadline = ContinuousClock.now + promptWait
        while promptCount() <= prompts {
            guard ContinuousClock.now < deadline else {
                openSettings()
                break
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        while promptCount() > prompts { try? await Task.sleep(for: .milliseconds(250)) }
        macOSIsAsking = false
        // System Settings comes up by starting or, if it was running, by coming to the front. The
        // user may be off to another app the next moment, so one look at the end would miss that.
        deadline = ContinuousClock.now + settingsWait
        while !(settingsWereAlreadyOpen ? settingsInFront() : settingsAreOpen()) {
            guard ContinuousClock.now < deadline else { return comeBack() }
            try? await Task.sleep(for: .milliseconds(50))
        }
        // It may quit again before the wait looks, which must still bring the request back.
        settingsWereOpen = true
    }

    /// Asks macOS for the permission. True if the app already has it.
    static func requestAccess() -> Bool {
        guard !CGRequestScreenCaptureAccess() else { return true }
        // Others report that on macOS 26 and later this alone can leave the app out of the list in
        // System Settings, where the user is sent to allow it, and that asking ScreenCaptureKit as
        // well gets it listed. That effect wasn't isolated here, so this is a precaution.
        Task { _ = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) }
        return false
    }

    /// Whether the app may capture the screen, as macOS tells a fresh process.
    static func isGrantedNow() async -> Bool {
        guard let executableURL = Bundle.main.executableURL else { return false }
        return (try? await exitStatus(of: executableURL, [checkArgument])) == 0
    }

    /// Opens a fresh copy of the app and quits this one, for the copy to use a permission this one
    /// can't see. False if it can't, as when it isn't running as an app, or was restarted already.
    static func restart() async -> Bool {
        guard !CommandLine.arguments.contains(restartedArgument) else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = [restartedArgument]
        do {
            _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
        } catch {
            return false
        }
        NSApp.terminate(nil)
        return true
    }

    /// macOS shows its privacy prompts in windows of this system process. Counting them needs no permission.
    static func systemPromptCount() -> Int {
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.count { $0[kCGWindowOwnerName] as? String == "universalAccessAuthWarn" }
    }

    private static let systemSettings = "com.apple.systempreferences"

    static func systemSettingsInFront() -> Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == systemSettings
    }

    static func systemSettingsAreOpen() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: systemSettings).isEmpty
    }

    // MARK: Capture errors

    static func isPermissionError(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == SCStreamError.errorDomain
            && error.code == SCStreamError.Code.userDeclined.rawValue
    }

    static func presentCaptureError(_ error: Error) async {
        NSApp.activate()
        let response = captureErrorAlert(error).runModal()
        guard isPermissionError(error) else { return }
        switch response {
        case .alertFirstButtonReturn:
            openSettings()
        case .alertThirdButtonReturn:
            await recover()
        default:
            break
        }
    }

    static func captureErrorAlert(_ error: Error) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Screen capture failed"
        alert.informativeText = error.localizedDescription
        if isPermissionError(error) {
            alert.informativeText = """
                Allow ScreenShotter in System Settings → Privacy & Security → \
                Screen & System Audio Recording, then relaunch the app.

                Already enabled, but capture still fails after installing another build? \
                Reset Permission clears ScreenShotter’s old permission so you can grant it again. \
                Other apps’ permissions are unchanged.
                """
            alert.addButton(withTitle: "Open System Settings")
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Reset Permission…")
        } else {
            alert.addButton(withTitle: "OK")
        }
        return alert
    }

    static func openSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        NSWorkspace.shared.open(url)
    }

    /// Whether `reset` acts on the app with this bundle identifier. It doesn't on a copy with another
    /// one or on an executable outside an app, where it would take the permission from the real app.
    static func resets(_ identifier: String? = Bundle.main.bundleIdentifier) -> Bool {
        identifier == bundleIdentifier
    }

    /// Never reset all apps or all services.
    /// The executable override lets tests exercise failures without changing TCC.
    static func reset(executableURL: URL = URL(fileURLWithPath: "/usr/bin/tccutil")) async throws {
        let status = try await exitStatus(of: executableURL, ["reset", "ScreenCapture", bundleIdentifier])
        guard status == 0 else { throw ResetError.failed(status) }
    }

    /// Runs a program to its end, off the UI thread. The status of one that was killed is its signal, never 0.
    private static func exitStatus(of executableURL: URL, _ arguments: [String]) async throws -> Int32 {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = executableURL
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }

    private enum ResetError: LocalizedError {
        case failed(Int32)

        var errorDescription: String? {
            switch self {
            case .failed(let status):
                "macOS could not reset ScreenShotter’s Screen Recording permission (exit code \(status))."
            }
        }
    }

    /// Resets the permission, or says how to do that by hand if it can't. True if it was reset.
    static func resetOrExplain() async -> Bool {
        do {
            try await reset()
            return true
        } catch {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = "Couldn’t reset permission"
            alert.informativeText = """
                \(error.localizedDescription)

                In Screen & System Audio Recording settings, remove ScreenShotter with the − button, \
                then use + to add it again. Enable it and relaunch the app.
                """
            alert.addButton(withTitle: "Open System Settings")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn { openSettings() }
            return false
        }
    }

    static func recover() async {
        guard await resetOrExplain() else { return }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Screen Recording permission reset"
        alert.informativeText = """
            Open Screen & System Audio Recording settings and enable ScreenShotter. \
            If it isn’t listed, click + and select this app:

            \(Bundle.main.bundleURL.path)

            Then choose Quit & Reopen when macOS asks, or quit and reopen ScreenShotter yourself. \
            Save any open screenshots before restarting.
            """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn { openSettings() }
    }
}
