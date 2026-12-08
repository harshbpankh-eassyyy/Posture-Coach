import AppKit
import SwiftUI

@main
struct PostureCoachApp: App {
    @StateObject private var coach = Coach()

    var body: some Scene {
        Window("Posture Coach", id: "coach") {
            Dashboard(coach: coach)
                .fixedSize()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        MenuBarExtra {
            CoachMenu(coach: coach)
        } label: {
            Image(systemName: coach.posture == .slouching ? "exclamationmark.circle" : "figure.seated.side")
                .accessibilityLabel("Posture Coach")
        }
        .menuBarExtraStyle(.menu)
    }
}

private struct CoachMenu: View {
    @ObservedObject var coach: Coach
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Posture Coach") {
            openWindow(id: "coach")
            NSApp.activate()
        }

        Divider()
        Text(coach.details.title)

        Button(coach.cameraAction, action: coach.toggleCamera)
            .disabled(coach.phase == .requesting)

        if coach.phase == .live, coach.posture != .framing {
            Button(coach.hasCalibration ? "Recalibrate upright" : "Calibrate upright", action: coach.calibrate)
                .disabled(isCalibrating)
        }

        Divider()
        Button("Quit Posture Coach") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var isCalibrating: Bool {
        if case .calibrating = coach.posture { return true }
        return false
    }
}
