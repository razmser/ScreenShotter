import SwiftUI

/// What the permission request shows.
final class PermissionRequest: ObservableObject {
    /// Whether macOS has been asked. It asks once; after that only System Settings grants the permission.
    @Published var asked = false
    /// Whether the permission was just reset, so macOS will ask again.
    @Published var wasReset = false
    /// Whether the permission is granted but out of reach of the running app, which couldn't restart for it.
    @Published var needsReopening = false
}

/// The app's only window until it may capture the screen. Explains why it needs the Screen Recording
/// permission before macOS asks for it; once macOS has asked, says how to grant it in System Settings;
/// and if the app can't restart to use the permission, asks the user to open it again.
struct PermissionRequestView: View {
    @ObservedObject var request: PermissionRequest

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            Text(request.needsReopening ? "ScreenShotter has Screen Recording permission"
                 : request.asked ? "ScreenShotter is waiting for Screen Recording permission"
                 : "ScreenShotter needs Screen Recording permission")
                .font(.headline)
            if request.needsReopening {
                Text("It can use the permission only after starting again. Quit ScreenShotter and open it again.")
            } else if request.asked {
                Text("""
                    Turn on ScreenShotter in System Settings → Privacy & Security → \
                    Screen & System Audio Recording. ScreenShotter opens once it’s allowed.
                    """)
                troubleshooting
            } else {
                Text("""
                    Everything ScreenShotter does starts with capturing your screen, which macOS allows \
                    only with this permission. ScreenShotter can’t work without it.
                    """)
                if request.wasReset {
                    Text("The old permission was reset. Click Allow to grant it again.")
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
                if request.needsReopening {
                    // Only opening the app again helps, so there is nothing else to offer.
                } else if request.asked {
                    Button("Open System Settings", action: ScreenRecordingPermission.openSettingsFromRequest)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Allow", action: ScreenRecordingPermission.ask)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
            .padding(.top, 4)
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// For when System Settings doesn't offer the switch, or the switch is on to no effect.
    private var troubleshooting: some View {
        VStack(spacing: 6) {
            Text("Not listed there? Quit System Settings and try again, or click + and select \(Bundle.main.bundleURL.path)")
                .textSelection(.enabled)
                .foregroundStyle(.secondary)
            if ScreenRecordingPermission.resets() {
                HStack(spacing: 4) {
                    Text("Already on? That’s another build’s permission.")
                        .foregroundStyle(.secondary)
                    Button("Reset Permission…") {
                        Task {
                            guard await ScreenRecordingPermission.resetOrExplain() else { return }
                            request.wasReset = true
                            request.asked = false
                        }
                    }
                    .buttonStyle(.link)
                }
            }
        }
        .font(.callout)
    }
}
