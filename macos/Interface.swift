import AppKit
import AVFoundation
import SwiftUI

enum Theme {
    static let canvas = Color(red: 0.058, green: 0.081, blue: 0.069)
    static let surface = Color(red: 0.083, green: 0.114, blue: 0.098)
    static let recessed = Color(red: 0.048, green: 0.070, blue: 0.057)
    static let edge = Color(red: 0.17, green: 0.23, blue: 0.20)
    static let text = Color(red: 0.93, green: 0.97, blue: 0.94)
    static let muted = Color(red: 0.66, green: 0.73, blue: 0.69)
    static let green = Color(red: 0.69, green: 0.94, blue: 0.77)
    static let amber = Color(red: 1, green: 0.81, blue: 0.53)
}

struct StatusDetails {
    let title: String
    let description: String
    let icon: String
    var color = Theme.green
}

extension Coach {
    var details: StatusDetails {
        switch phase {
        case .off:
            if hasCalibration {
                return StatusDetails(title: "Monitoring paused", description: "Resume when you're back at your desk.", icon: "pause.circle", color: Theme.muted)
            }
            return StatusDetails(title: "Set your upright baseline", description: "Start the camera, then sit upright to calibrate.", icon: "viewfinder")
        case .requesting:
            return StatusDetails(title: "Allow camera access", description: "Choose Allow in the macOS permission prompt.", icon: "lock", color: Theme.muted)
        case .starting:
            return StatusDetails(title: "Starting the camera", description: "The preview will appear as soon as the camera is ready.", icon: "video", color: Theme.muted)
        case .denied:
            return StatusDetails(title: "Camera access needed", description: "Allow Posture Coach under Privacy & Security → Camera.", icon: "lock", color: Theme.amber)
        case let .unavailable(message):
            return StatusDetails(title: "Camera unavailable", description: message, icon: "video.slash", color: Theme.amber)
        case .live:
            switch posture {
            case .framing:
                return StatusDetails(title: "Find your position", description: "Face the camera with both eyes and shoulders visible.", icon: "viewfinder")
            case .ready:
                return StatusDetails(title: "Ready to calibrate", description: "Sit comfortably upright and select Calibrate upright.", icon: "person.crop.rectangle")
            case .calibrating:
                return StatusDetails(title: "Hold that posture", description: "Stay comfortably upright for three seconds.", icon: "timer")
            case .upright:
                return StatusDetails(title: "Monitoring posture", description: "You’ll get a reminder if you drift from your baseline for a few seconds.", icon: "checkmark.circle")
            case .slouching:
                return StatusDetails(title: "Time to straighten up", description: "Sit tall and relax your shoulders.", icon: "arrow.up.circle", color: Theme.amber)
            }
        }
    }
}

struct Dashboard: View {
    @ObservedObject var coach: Coach

    var body: some View {
        VStack(alignment: .leading, spacing: 21) {
            header

            HStack(alignment: .top, spacing: 16) {
                cameraCard.frame(width: 479)
                settingsCard.frame(width: 313)
            }

            HStack(spacing: 7) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 12, weight: .medium))
                Text("Camera frames stay on your Mac and are never recorded.")
                    .font(.system(size: 12))
            }
            .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 28)
        .padding(.top, 34)
        .padding(.bottom, 23)
        .background(Theme.canvas)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            coach.refreshPermissions()
        }
    }

    private var header: some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Theme.green)
                Image(systemName: "figure.seated.side")
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(Theme.canvas)
                    .accessibilityHidden(true)
            }
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 3) {
                Text("Posture Coach")
                    .font(.system(size: 28, weight: .semibold))
                    .tracking(-0.8)
                    .accessibilityAddTraits(.isHeader)
                Text("Camera-based reminders while you work")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
        }
    }

    private var cameraCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label("Camera preview", systemImage: "video")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                HStack(spacing: 6) {
                    Circle().fill(coach.phase == .live ? Theme.green : Theme.muted.opacity(0.72))
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                    Text(coach.phase == .live ? "Live" : coach.phase == .starting ? "Starting" : "Camera off")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(coach.phase == .live ? Theme.green : Theme.muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.recessed, in: Capsule())
            }

            ZStack {
                Theme.recessed
                if coach.phase == .live || coach.phase == .starting {
                    CameraPreview(session: coach.camera.session)
                        .accessibilityHidden(true)
                }
                if coach.phase != .live {
                    StandbyPreview(starting: coach.phase == .starting)
                }
                if coach.phase == .live {
                    FramingBrackets()
                        .stroke(.white.opacity(0.64), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .padding(17)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(height: 266)
            .clipShape(.rect(cornerRadius: 11))
            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(Theme.edge, lineWidth: 1) }

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: coach.details.icon)
                    .foregroundStyle(coach.details.color)
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 22, height: 20)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(coach.details.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(coach.details.color)
                    Text(coach.details.description)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if case let .calibrating(progress) = coach.posture, coach.phase == .live {
                        ProgressView(value: progress)
                            .tint(Theme.green)
                            .accessibilityLabel("Calibration progress")
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(height: 51, alignment: .topLeading)
        }
        .modifier(Card())
    }

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Controls")
                .font(.system(size: 15, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 8) {
                Button(action: coach.toggleCamera) {
                    Label(coach.cameraAction, systemImage: actionIcon)
                }
                .buttonStyle(CoachButton(primary: true))
                .disabled(coach.phase == .requesting)

                Button(action: coach.calibrate) {
                    Label(coach.hasCalibration ? "Recalibrate upright" : "Calibrate upright", systemImage: "viewfinder")
                }
                .buttonStyle(CoachButton())
                .disabled(!canCalibrate)
            }

            Rectangle().fill(Theme.edge).frame(height: 1).accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                Text("Slouch sensitivity")
                    .font(.system(size: 13, weight: .semibold))
                Picker("Slouch sensitivity", selection: $coach.sensitivity) {
                    ForEach(Sensitivity.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.large)
                Text("Higher sensitivity catches smaller changes in posture.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
            }

            Toggle(isOn: $coach.soundEnabled) {
                Label("Play a chime", systemImage: "speaker.wave.2")
                    .font(.system(size: 13, weight: .medium))
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(Theme.green)

            Spacer(minLength: 0)

            Button(action: coach.testReminder) {
                Label("Test reminder", systemImage: "bell")
            }
            .buttonStyle(CoachButton())
        }
        .frame(height: 365, alignment: .topLeading)
        .modifier(Card())
    }

    private var actionIcon: String {
        switch coach.phase {
        case .starting, .live: "pause.fill"
        case .denied: "gearshape"
        case .unavailable: "arrow.clockwise"
        case .off, .requesting: "video"
        }
    }

    private var canCalibrate: Bool {
        guard coach.phase == .live else { return false }
        if case .calibrating = coach.posture { return false }
        return coach.posture != .framing
    }
}

private struct Card: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.edge, lineWidth: 1) }
    }
}

private struct CoachButton: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 35)
            .foregroundStyle(primary ? Theme.canvas : Theme.text)
            .background(primary ? Theme.green : Theme.recessed, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(primary ? .clear : Theme.edge, lineWidth: 1) }
            .opacity(!enabled ? 0.43 : configuration.isPressed ? 0.72 : 1)
            .contentShape(.rect)
    }
}

private struct StandbyPreview: View {
    var starting: Bool

    var body: some View {
        ZStack {
            RadialGradient(colors: [Theme.surface, Theme.recessed], center: .center, startRadius: 15, endRadius: 205)
            FramingBrackets()
                .stroke(Theme.edge, style: StrokeStyle(lineWidth: 1.25, lineCap: .round))
                .frame(width: 162, height: 122)
                .accessibilityHidden(true)
            if starting {
                ProgressView().controlSize(.small).tint(Theme.green)
                    .accessibilityLabel("Starting camera")
            } else {
                Image(systemName: "video.slash")
                    .font(.system(size: 27, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct FramingBrackets: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let length: CGFloat = 14
        for x in [rect.minX, rect.maxX] {
            for y in [rect.minY, rect.maxY] {
                let dx = x == rect.minX ? length : -length
                let dy = y == rect.minY ? length : -length
                path.move(to: CGPoint(x: x, y: y + dy))
                path.addLine(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x + dx, y: y))
            }
        }
        return path
    }
}

private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> PreviewView {
        PreviewView(session: session)
    }

    func updateNSView(_ view: PreviewView, context: Context) {
        view.mirrorIfAvailable()
    }

    final class PreviewView: NSView {
        let preview: AVCaptureVideoPreviewLayer

        init(session: AVCaptureSession) {
            preview = AVCaptureVideoPreviewLayer(session: session)
            super.init(frame: .zero)
            preview.videoGravity = .resizeAspect
            wantsLayer = true
            layer?.addSublayer(preview)
        }

        required init?(coder: NSCoder) { nil }

        override func layout() {
            super.layout()
            preview.frame = bounds
            mirrorIfAvailable()
        }

        func mirrorIfAvailable() {
            guard let connection = preview.connection, connection.isVideoMirroringSupported,
                  !connection.isVideoMirrored else { return }
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
    }
}

struct ReminderCard: View {
    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: "arrow.up")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Theme.amber)
                .frame(width: 40, height: 40)
                .background(Theme.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text("Time to straighten up")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("Sit tall and relax your shoulders.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(width: 338, height: 92)
        .background(Theme.surface, in: .rect(cornerRadius: 15))
        .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(Theme.amber.opacity(0.48), lineWidth: 1) }
        .accessibilityElement(children: .combine)
        .preferredColorScheme(.dark)
    }
}
