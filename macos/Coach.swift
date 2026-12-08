import AppKit
import AVFoundation
import SwiftUI

@MainActor
final class Coach: ObservableObject {
    enum Phase: Equatable {
        case off
        case requesting
        case starting
        case live
        case denied
        case unavailable(String)

        var canPause: Bool { self == .starting || self == .live }
    }

    @Published private(set) var phase: Phase = .off
    @Published private(set) var posture: PostureTracker.State = .framing
    @Published var sensitivity: Sensitivity {
        didSet { UserDefaults.standard.set(sensitivity.rawValue, forKey: "sensitivity") }
    }
    @Published var soundEnabled: Bool {
        didSet { UserDefaults.standard.set(soundEnabled, forKey: "soundEnabled") }
    }

    let camera = Camera()
    private let reminder = ReminderPresenter()
    private var tracker = PostureTracker()
    private var captureID: UUID?
    private var deviceID: String?
    private var frameWatchdog: Task<Void, Never>?
    private var lastFrame: TimeInterval = 0

    init() {
        sensitivity = UserDefaults.standard.string(forKey: "sensitivity").flatMap(Sensitivity.init(rawValue:)) ?? .balanced
        soundEnabled = UserDefaults.standard.object(forKey: "soundEnabled") as? Bool ?? true
    }

    var hasCalibration: Bool { tracker.baseline != nil }

    var cameraAction: String {
        switch phase {
        case .off: hasCalibration ? "Resume camera" : "Start camera"
        case .requesting: "Waiting for permission…"
        case .starting, .live: "Pause camera"
        case .denied: "Open Camera Settings"
        case .unavailable: "Retry camera"
        }
    }

    func toggleCamera() {
        switch phase {
        case .starting, .live: stopCamera()
        case .requesting: break
        case .denied:
            if AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
                startCamera()
            } else if let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                NSWorkspace.shared.open(settings)
            }
        case .off, .unavailable: startCamera()
        }
    }

    func calibrate() {
        guard phase == .live, posture != .framing else { return }
        tracker.calibrate()
        posture = tracker.state
        reminder.dismiss()
    }

    func testReminder() {
        reminder.show(sound: soundEnabled)
    }

    func refreshPermissions() {
        if phase == .denied, AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
            phase = .off
        }
    }

    private func startCamera() {
        let id = UUID()
        captureID = id

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            beginCapture(id: id)
        case .notDetermined:
            phase = .requesting
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                guard captureID == id else { return }
                if granted {
                    beginCapture(id: id)
                } else {
                    captureID = nil
                    phase = .denied
                }
            }
        case .denied, .restricted:
            captureID = nil
            phase = .denied
        @unknown default:
            captureID = nil
            phase = .denied
        }
    }

    private func beginCapture(id: UUID) {
        phase = .starting
        lastFrame = ProcessInfo.processInfo.systemUptime
        camera.start { [weak self] event in
            Task { @MainActor [weak self] in self?.receive(event, id: id) }
        }
        frameWatchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self, captureID == id else { return }
                if ProcessInfo.processInfo.systemUptime - lastFrame > 8 {
                    stopCamera(nextPhase: .unavailable("The camera stopped sending video. Try restarting it."))
                    return
                }
            }
        }
    }

    private func stopCamera(nextPhase: Phase = .off) {
        captureID = nil
        frameWatchdog?.cancel()
        frameWatchdog = nil
        camera.stop()
        tracker.resetTracking(keepBaseline: true)
        posture = tracker.state
        reminder.dismiss()
        phase = nextPhase
    }

    private func receive(_ event: Camera.Event, id: UUID) {
        guard captureID == id else { return }
        switch event {
        case let .failed(message):
            stopCamera(nextPhase: .unavailable(message))
        case let .frame(features, time, cameraID):
            lastFrame = ProcessInfo.processInfo.systemUptime
            if deviceID != cameraID {
                deviceID = cameraID
                tracker.resetTracking(keepBaseline: false)
            }
            if phase != .live { phase = .live }

            let update = tracker.update(features, at: time, sensitivity: sensitivity)
            if posture != update.state {
                if posture == .slouching { reminder.dismiss() }
                posture = update.state
            }
            if update.remind { reminder.show(sound: soundEnabled) }
        }
    }
}

@MainActor
final class ReminderPresenter {
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(sound: Bool) {
        let panel = panel ?? makePanel()
        self.panel = panel

        let pointer = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: frame.maxX - panel.frame.width - 18, y: frame.maxY - panel.frame.height - 14))
        }
        panel.orderFrontRegardless()
        if sound {
            if let chime = NSSound(named: NSSound.Name("Glass")) {
                chime.play()
            } else {
                NSSound.beep()
            }
        }

        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(7))
            guard !Task.isCancelled else { return }
            self?.panel?.orderOut(nil)
        }
    }

    func dismiss() {
        hideTask?.cancel()
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 338, height: 92),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Posture reminder"
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: ReminderCard())
        return panel
    }
}
