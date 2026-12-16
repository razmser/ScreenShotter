import AppKit
import ScreenCaptureKit
import SwiftUI
import XCTest
@testable import Screenshotter

@MainActor
final class ScreenRecordingPermissionTests: XCTestCase {
    override func tearDown() async throws {
        // Ends a wait that a test left open, and closes its request.
        ScreenRecordingPermission.startHere()
    }

    func testAppStartsRightAwayWithPermission() {
        var started = false
        ScreenRecordingPermission.whenGranted(isGranted: { true }) { started = true }
        XCTAssertTrue(started)
        XCTAssertFalse(ScreenRecordingPermission.showRequest())
    }

    func testAppWaitsBehindTheRequestAndRestartsOnceGranted() async throws {
        let (macOS, request) = try await grantAfterWaiting(restarts: true, toThisProcess: false)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(macOS.restarts, 1)
        XCTAssertEqual(macOS.starts, 0, "The fresh copy starts instead")
        XCTAssertFalse(request.isVisible, "The request leaves the screen once the permission is granted")
    }

    func testAppStartsAsItIsIfItCannotRestartButSeesThePermission() async throws {
        let (macOS, request) = try await grantAfterWaiting(restarts: false, toThisProcess: true)
        try await wait("The app starts") { macOS.starts == 1 }
        XCTAssertEqual(macOS.restarts, 1)
        XCTAssertFalse(request.isVisible)
        XCTAssertFalse(ScreenRecordingPermission.showRequest(), "The request is closed for good")
    }

    func testAppAsksToBeReopenedIfItCanNeitherRestartNorSeeThePermission() async throws {
        let (macOS, request) = try await grantAfterWaiting(restarts: false, toThisProcess: false)
        let content = try XCTUnwrap(request.contentViewController as? NSHostingController<PermissionRequestView>)
        try await wait("The request says that only opening the app again helps") { content.rootView.request.needsReopening }
        XCTAssertTrue(request.isVisible)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(macOS.restarts, 1)
        XCTAssertEqual(macOS.starts, 0, "The app can't capture the screen from this process")
    }

    func testAppStartsWhenMacOSSaysItIsAllowed() async throws {
        let macOS = MacOS()
        let request = try launchWithoutPermission(on: macOS)
        request.orderOut(nil)  // As the click on Allow does.
        await ScreenRecordingPermission.handOff(ask: { true }, promptCount: { 0 }, settingsAreOpen: { false },
                                                settingsInFront: { false }, openSettings: {})
        XCTAssertEqual(macOS.starts, 1)
        XCTAssertFalse(ScreenRecordingPermission.showRequest(), "The request is closed for good")
        XCTAssertFalse(request.isVisible)

        (macOS.settingsAreOpen, macOS.settingsInFront, macOS.granted) = (true, true, true)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(macOS.restarts, 0, "The app has stopped waiting")
        XCTAssertLessThanOrEqual(macOS.checks, 1, "At most the look that was due")
    }

    func testReopeningTheAppLeavesTheMacOSPromptAlone() async throws {
        final class Prompt { var isUp = false }
        let prompt = Prompt()
        let request = try launchWithoutPermission(on: MacOS())
        request.orderOut(nil)  // As the click on Allow does.
        let handOff = Task {
            await ScreenRecordingPermission.handOff(
                ask: {
                    prompt.isUp = true
                    return false
                },
                promptCount: { prompt.isUp ? 1 : 0 },
                settingsAreOpen: { false }, settingsInFront: { false }, openSettings: {},
                settingsWait: .milliseconds(100))
        }
        try await wait("macOS asks") { prompt.isUp }
        XCTAssertTrue(ScreenRecordingPermission.showRequest(), "The app is still waiting")
        XCTAssertFalse(request.isVisible, "The request must not join the macOS prompt")

        prompt.isUp = false  // Deny.
        await handOff.value
        XCTAssertTrue(request.isVisible, "Deny leaves nothing on screen, so the request comes back")
        request.orderOut(nil)
        XCTAssertTrue(ScreenRecordingPermission.showRequest())
        XCTAssertTrue(request.isVisible, "Without the prompt, opening the app again brings the request back")
    }

    func testRequestMakesWayWhenSystemSettingsComesToTheFront() async throws {
        let macOS = MacOS()
        macOS.settingsAreOpen = true
        let request = try launchWithoutPermission(on: macOS)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(request.isVisible, "System Settings running in the background doesn't keep the request away")

        macOS.settingsInFront = true
        try await wait("The request makes way for System Settings") { !request.isVisible }

        XCTAssertTrue(ScreenRecordingPermission.showRequest())
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(request.isVisible, "Opening the app again brings the request back, and it stays")
    }

    func testRequestShowsAtLaunchAlthoughSystemSettingsIsInFront() async throws {
        let macOS = MacOS()
        (macOS.settingsAreOpen, macOS.settingsInFront) = (true, true)
        let request = try launchWithoutPermission(on: macOS)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(request.isVisible, "Nothing else tells the user why the app didn't start")
    }

    func testRequestComesBackIfSystemSettingsQuitsBeforeTheWaitSeesIt() async throws {
        let request = try launchWithoutPermission(on: MacOS())
        request.orderOut(nil)  // As the click on Open System Settings does.
        // It comes up for the hand-off, but is gone again at the wait's next look.
        let result = await handOff(prompts: [0], promptWait: .zero, settingsOpen: [false, true])
        XCTAssertTrue(result == (openedSettings: 1, cameBack: 0, started: 0))
        try await wait("The request comes back") { request.isVisible }
    }

    /// A stand-in macOS for an app that was launched without the permission.
    private final class MacOS {
        var granted = false, grantedToThisProcess = false, restartsApp = true
        var settingsAreOpen = false, settingsInFront = false
        var checks = 0, restarts = 0, starts = 0
    }

    /// Launches the app without the permission. The result is its request.
    private func launchWithoutPermission(on macOS: MacOS) throws -> NSWindow {
        // The request's Allow and Quit are live: Allow would ask the real macOS for the permission,
        // and Quit would end the test run. So the test runner may not become the active app, which
        // keeps keys from the request, and clicks pass through it.
        let policy = NSApplication.shared.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        addTeardownBlock { @MainActor in _ = NSApp.setActivationPolicy(policy) }
        // Setting it answers false when nothing changed, so what counts is the policy itself.
        guard NSApp.activationPolicy() == .prohibited else {
            XCTFail("The test runner could become the active app while the request's live buttons are on screen")
            throw CancellationError()
        }
        ScreenRecordingPermission.whenGranted(
            isGranted: { macOS.grantedToThisProcess },
            isGrantedNow: {
                macOS.checks += 1
                return macOS.granted
            },
            settingsAreOpen: { macOS.settingsAreOpen },
            settingsInFront: { macOS.settingsInFront },
            checkingEvery: .milliseconds(10),
            checksAfterSettings: 3,
            restart: {
                macOS.restarts += 1
                return macOS.restartsApp
            },
            { macOS.starts += 1 })
        let request = try XCTUnwrap(NSApp.windows.first {
            $0.isVisible && $0.contentViewController is NSHostingController<PermissionRequestView>
        })
        request.ignoresMouseEvents = true
        XCTAssertEqual(request.title, "ScreenShotter", "VoiceOver and window lists need a name for it")
        return request
    }

    /// Launches without the permission and grants it in a stand-in System Settings, with the request on screen.
    private func grantAfterWaiting(restarts: Bool, toThisProcess: Bool) async throws -> (MacOS, request: NSWindow) {
        let macOS = MacOS()
        macOS.restartsApp = restarts
        let request = try launchWithoutPermission(on: macOS)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(macOS.checks, 0, "Nothing grants the permission while System Settings is closed")
        XCTAssertTrue(request.isVisible)

        macOS.settingsAreOpen = true
        try await wait("The request makes way for System Settings") { !request.isVisible }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(macOS.checks, 0, "Nobody grants the permission while System Settings is in the background")

        macOS.settingsInFront = true
        try await wait("The app looks for the permission while the user is in System Settings") { macOS.checks > 0 }
        macOS.settingsInFront = false
        let checks = macOS.checks
        try await wait("It keeps looking after the user left, as the permission can arrive just then") {
            macOS.checks == checks + 3
        }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(macOS.checks, checks + 3, "But not for as long as System Settings sits in the background")
        XCTAssertFalse(request.isVisible, "The request stays away while System Settings is running")

        macOS.settingsAreOpen = false
        try await wait("Closing System Settings without allowing the app brings the request back") { request.isVisible }
        XCTAssertEqual(macOS.checks, checks + 4, "The app looks once more after System Settings quit")
        XCTAssertEqual(macOS.restarts, 0)

        (macOS.settingsAreOpen, macOS.settingsInFront) = (true, true)
        (macOS.granted, macOS.grantedToThisProcess) = (true, toThisProcess)
        try await wait("The app restarts to use the permission") { macOS.restarts == 1 }
        return (macOS, request)
    }

    /// Waits, for up to 5 seconds, for something the app does in its own time.
    private func wait(_ expectation: String, file: StaticString = #filePath, line: UInt = #line,
                      for condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), expectation, file: file, line: line)
    }

    func testHandOffKeepsOneThingOnScreen() async {
        // macOS says that the app is allowed already: it starts.
        var result = await handOff(alreadyAllowed: true, prompts: [0])
        XCTAssertTrue(result == (openedSettings: 0, cameBack: 0, started: 1))

        // macOS has asked before, so it stays silent: the way on is System Settings.
        // A prompt that was already up, for another app, isn't an answer.
        result = await handOff(prompts: [1], settingsOpen: [false, false, true])
        XCTAssertTrue(result == (openedSettings: 1, cameBack: 0, started: 0))

        // System Settings doesn't come up, which leaves nothing on screen.
        result = await handOff(prompts: [1])
        XCTAssertTrue(result == (openedSettings: 1, cameBack: 1, started: 0))

        // macOS asks and the user opens System Settings from its prompt. It starts, but is slow to
        // come to the front.
        result = await handOff(prompts: [0, 1, 0], settingsOpen: [false, false, true])
        XCTAssertTrue(result == (openedSettings: 0, cameBack: 0, started: 0))

        // System Settings was running already. It comes to the front, and the user moves on to another app.
        result = await handOff(prompts: [0, 1, 0], settingsOpen: [true], settingsInFront: [false, true, false])
        XCTAssertTrue(result == (openedSettings: 0, cameBack: 0, started: 0))

        // macOS asks and the user denies, which leaves nothing on screen,
        result = await handOff(prompts: [0, 1, 1, 0])
        XCTAssertTrue(result == (openedSettings: 0, cameBack: 1, started: 0))

        // also with System Settings running in the background.
        result = await handOff(prompts: [0, 1, 0], settingsOpen: [true])
        XCTAssertTrue(result == (openedSettings: 0, cameBack: 1, started: 0))
    }

    /// Hands off to a stand-in macOS that answers each successive look with the next of the given
    /// values, and the looks after those with the last one.
    private func handOff(alreadyAllowed: Bool = false, prompts: [Int], promptWait: Duration = .milliseconds(200),
                         settingsOpen: [Bool] = [false], settingsInFront: [Bool] = [false]
    ) async -> (openedSettings: Int, cameBack: Int, started: Int) {
        final class Seen { var openedSettings = 0, cameBack = 0, started = 0 }
        let seen = Seen()
        func looks<Value>(_ values: [Value]) -> @MainActor () -> Value {
            var looks = 0
            return {
                defer { looks += 1 }
                return values[min(looks, values.count - 1)]
            }
        }
        await ScreenRecordingPermission.handOff(
            ask: { alreadyAllowed },
            promptCount: looks(prompts),
            settingsAreOpen: looks(settingsOpen),
            settingsInFront: looks(settingsInFront),
            openSettings: { seen.openedSettings += 1 },
            comeBack: { seen.cameBack += 1 },
            start: { seen.started += 1 },
            promptWait: promptWait, settingsWait: .milliseconds(200))
        return (seen.openedSettings, seen.cameBack, seen.started)
    }

    func testResetIsOfferedOnlyToTheAppItResets() {
        XCTAssertTrue(ScreenRecordingPermission.resets("com.razmser.screenshotter"))
        XCTAssertFalse(ScreenRecordingPermission.resets("com.razmser.screenshotter.copy"),
                       "A copy has a permission of its own")
        XCTAssertFalse(ScreenRecordingPermission.resets(nil), "As under `swift run`, outside an app")
        XCTAssertFalse(ScreenRecordingPermission.resets(), "The test runner isn't ScreenShotter")
    }

    func testRecoveryIsOfferedOnlyForScreenRecordingDenials() {
        _ = NSApplication.shared
        let denied = NSError(domain: SCStreamError.errorDomain,
                             code: SCStreamError.Code.userDeclined.rawValue)
        XCTAssertTrue(ScreenRecordingPermission.captureErrorAlert(denied).buttons
            .contains { $0.title == "Reset Permission…" })

        for error in [
            NSError(domain: SCStreamError.errorDomain, code: SCStreamError.Code.internalError.rawValue),
            NSError(domain: NSCocoaErrorDomain, code: SCStreamError.Code.userDeclined.rawValue),
        ] {
            let alert = ScreenRecordingPermission.captureErrorAlert(error)
            XCTAssertFalse(alert.buttons.contains { $0.title == "Reset Permission…" })
            XCTAssertEqual(alert.informativeText, error.localizedDescription)
        }
    }

    func testResetScopesTheActualSubprocessToThisAppAndScreenRecording() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        // A stand-in executable checks the real argv without touching privacy permissions.
        let script = try executable(in: directory, contents: """
            #!/bin/sh
            [ "$#" -eq 3 ] && [ "$1" = reset ] && [ "$2" = ScreenCapture ] && \
            [ "$3" = com.razmser.screenshotter ] || exit 42
            """)
        try await ScreenRecordingPermission.reset(executableURL: script)
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let plist = try XCTUnwrap(NSDictionary(contentsOf: repo.appendingPathComponent("Resources/Info.plist")))
        XCTAssertEqual(plist["CFBundleIdentifier"] as? String, ScreenRecordingPermission.bundleIdentifier)
    }

    func testResetReportsNonzeroExitAndLaunchFailures() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = try executable(in: directory, contents: "#!/bin/sh\nexit 17\n")
        do {
            try await ScreenRecordingPermission.reset(executableURL: script)
            XCTFail("A failed reset must not report success")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("17"))
        }

        do {
            try await ScreenRecordingPermission.reset(executableURL: directory.appendingPathComponent("missing"))
            XCTFail("A launch failure must not report success")
        } catch {
            XCTAssertFalse(error.localizedDescription.isEmpty)
        }
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func executable(in directory: URL, contents: String) throws -> URL {
        let url = directory.appendingPathComponent("tccutil-test")
        try contents.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }
}
