import Foundation

enum Sensitivity: String, CaseIterable, Identifiable {
    case low = "Low"
    case balanced = "Balanced"
    case high = "High"

    var id: String { rawValue }

    var threshold: Double {
        switch self {
        case .low: 1.30
        case .balanced: 1
        case .high: 0.75
        }
    }
}

struct PoseFeatures: Sendable {
    let faceHeight: Double
    let faceWidth: Double
    let pitch: Double?
    let yaw: Double?
    let shoulderHeight: Double?

    func deviation(from baseline: Self) -> Double {
        // Distances use the calibrated face width so they scale with camera distance.
        let headDrop = max(0, (baseline.faceHeight - faceHeight) / baseline.faceWidth)
        let headLowered = headDrop / 0.26
        let baselineYaw = baseline.yaw ?? 0
        if abs((yaw ?? baselineYaw) - baselineYaw) > 0.52 {
            return headLowered * 0.55
        }

        let leanedIn = max(0, faceWidth / baseline.faceWidth - 1) / 0.14
        let relativeDrop: Double
        if let shoulderHeight, let baselineShoulder = baseline.shoulderHeight {
            let clearanceLoss = (baseline.faceHeight - baselineShoulder) - (faceHeight - shoulderHeight)
            relativeDrop = max(0, clearanceLoss / baseline.faceWidth) / 0.32
        } else {
            relativeDrop = 0
        }
        let headTilt: Double
        if let pitch, let baselinePitch = baseline.pitch {
            headTilt = min(max(0, (pitch - baselinePitch) / 0.30), 1)
        } else {
            headTilt = 0
        }

        let lowered = max(headLowered, relativeDrop)
        let agreement = min(0.35, 0.5 * min(lowered, leanedIn))
        let tiltSupport = 0.20 * headTilt * min(1, max(lowered, leanedIn))
        return max(lowered, leanedIn) + agreement + tiltSupport
    }

    static func median(of samples: [Self]) -> Self {
        func median(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            return sorted[sorted.count / 2]
        }
        func optionalMedian(_ keyPath: KeyPath<Self, Double?>) -> Double? {
            let values = samples.compactMap { $0[keyPath: keyPath] }
            return values.count >= max(3, samples.count / 3) ? median(values) : nil
        }

        return Self(
            faceHeight: median(samples.map(\.faceHeight)),
            faceWidth: median(samples.map(\.faceWidth)),
            pitch: optionalMedian(\.pitch),
            yaw: optionalMedian(\.yaw),
            shoulderHeight: optionalMedian(\.shoulderHeight)
        )
    }
}

struct PostureTracker {
    enum State: Equatable {
        case framing
        case ready
        case calibrating(Double)
        case upright
        case slouching
    }

    struct Update {
        let state: State
        var remind = false
    }

    private(set) var baseline: PoseFeatures?
    private(set) var state: State = .framing
    private var calibration: [PoseFeatures]?
    private var calibrationStart: TimeInterval?
    private var lastPose: TimeInterval?
    private var previousFrameHadPose = false
    private var deviation: Double?
    private var slouchDuration: TimeInterval = 0
    private var recoveryDuration: TimeInterval = 0
    private var lastReminder: TimeInterval?

    mutating func calibrate() {
        baseline = nil
        calibration = []
        calibrationStart = nil
        clearDetection()
        state = .calibrating(0)
    }

    mutating func resetTracking(keepBaseline: Bool) {
        if !keepBaseline { baseline = nil }
        calibration = nil
        calibrationStart = nil
        lastPose = nil
        previousFrameHadPose = false
        clearDetection()
        state = .framing
    }

    mutating func update(_ features: PoseFeatures?, at time: TimeInterval, sensitivity: Sensitivity) -> Update {
        if let lastPose, time - lastPose > 1.15 {
            self.lastPose = nil
            previousFrameHadPose = false
            clearDetection()
            if calibration != nil {
                calibration = []
                calibrationStart = nil
            }
            state = .framing
        }

        // A short dropout preserves earlier evidence but never counts as time spent slouching.
        let interval = lastPose.map { min(0.30, max(0, time - $0)) } ?? 0
        let observedTime = previousFrameHadPose ? interval : 0
        previousFrameHadPose = features != nil
        guard let features else { return Update(state: state) }
        lastPose = time

        if var samples = calibration {
            if calibrationStart == nil { calibrationStart = time }
            samples.append(features)
            let elapsed = time - (calibrationStart ?? time)
            if elapsed >= 3, samples.count >= 8 {
                baseline = PoseFeatures.median(of: samples)
                calibration = nil
                calibrationStart = nil
                state = .upright
            } else {
                calibration = samples
                state = .calibrating(min(elapsed / 3, 0.99))
            }
            return Update(state: state)
        }

        guard let baseline else {
            state = .ready
            return Update(state: state)
        }

        let reading = min(2.5, features.deviation(from: baseline))
        let weight = 1 - exp(-interval / 0.28)
        let filtered = deviation.map { $0 + weight * (reading - $0) } ?? reading
        deviation = filtered
        let threshold = sensitivity.threshold

        if state == .slouching {
            if filtered < threshold * 0.68 {
                recoveryDuration += observedTime
                if recoveryDuration >= 0.85 {
                    clearDetection()
                    state = .upright
                }
            } else {
                recoveryDuration = 0
                if let lastReminder, time - lastReminder >= 45 {
                    self.lastReminder = time
                    return Update(state: state, remind: true)
                }
            }
        } else {
            state = .upright
            if filtered >= threshold {
                slouchDuration += observedTime
                if slouchDuration >= 2.2 {
                    state = .slouching
                    lastReminder = time
                    return Update(state: state, remind: true)
                }
            } else {
                let decay = filtered < threshold * 0.72 ? 2.0 : 0.5
                slouchDuration = max(0, slouchDuration - observedTime * decay)
            }
        }

        return Update(state: state)
    }

    private mutating func clearDetection() {
        deviation = nil
        slouchDuration = 0
        recoveryDuration = 0
        lastReminder = nil
    }
}
