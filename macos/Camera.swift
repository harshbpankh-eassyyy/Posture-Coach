import AVFoundation
import CoreMedia
import Foundation
import Vision

final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Event: Sendable {
        case frame(PoseFeatures?, time: TimeInterval, deviceID: String)
        case failed(String)
    }

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "local.posture-coach.capture", qos: .userInitiated)
    private let poseDetector = PoseDetector()
    private var input: AVCaptureDeviceInput?
    private var output: AVCaptureVideoDataOutput?
    private var event: (@Sendable (Event) -> Void)?
    private var lastFrameTime: TimeInterval = 0
    private var consecutiveVisionFailures = 0
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: session, queue: nil) { [weak self] _ in
                self?.queue.async { [weak self] in
                    self?.fail("Camera access was interrupted. Close any other app using it, then try again.")
                }
            })
        }
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    func start(onEvent: @escaping @Sendable (Event) -> Void) {
        queue.async { [self] in
            event = onEvent
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified)
                    ?? AVCaptureDevice.default(for: .video) else {
                fail("No camera was found. Connect a camera and try again.")
                return
            }

            do {
                try configure(device)
                lastFrameTime = 0
                consecutiveVisionFailures = 0
                session.startRunning()
                if !session.isRunning {
                    fail("The camera couldn't start. Close any other app using it, then try again.")
                }
            } catch {
                fail("The camera couldn't open. Check that it's available and try again.")
            }
        }
    }

    func stop() {
        queue.async { [self] in stopSession() }
    }

    private func configure(_ device: AVCaptureDevice) throws {
        let newInput = try AVCaptureDeviceInput(device: device)
        let newOutput = AVCaptureVideoDataOutput()
        newOutput.alwaysDiscardsLateVideoFrames = true
        newOutput.setSampleBufferDelegate(self, queue: queue)

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(newInput) else { throw ConfigurationError.unsupported }
        session.addInput(newInput)
        input = newInput
        if session.canSetSessionPreset(.vga640x480) {
            session.sessionPreset = .vga640x480
        } else if session.canSetSessionPreset(.medium) {
            session.sessionPreset = .medium
        }

        guard session.canAddOutput(newOutput) else { throw ConfigurationError.unsupported }
        session.addOutput(newOutput)
        output = newOutput
    }

    private enum ConfigurationError: Error { case unsupported }

    private func stopSession() {
        event = nil
        if session.isRunning { session.stopRunning() }
        guard input != nil || output != nil else { return }
        session.beginConfiguration()
        if let output {
            output.setSampleBufferDelegate(nil, queue: nil)
            session.removeOutput(output)
        }
        if let input { session.removeInput(input) }
        session.commitConfiguration()
        input = nil
        output = nil
    }

    private func fail(_ message: String) {
        guard let event else { return }
        stopSession()
        event(.failed(message))
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard output === self.output, let event, let input, now - lastFrameTime >= 0.16,
              let image = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrameTime = now

        let width = CVPixelBufferGetWidth(image)
        let height = CVPixelBufferGetHeight(image)
        let aspect = Double(width) / Double(height)
        let handler = VNImageRequestHandler(cvPixelBuffer: image, orientation: .up)

        do {
            let features = try poseDetector.measure(in: handler, aspect: aspect)
            consecutiveVisionFailures = 0
            event(.frame(features, time: now, deviceID: input.device.uniqueID))
        } catch {
            consecutiveVisionFailures += 1
            if consecutiveVisionFailures >= 12 {
                fail("Live posture detection couldn't read the camera image. Try restarting the camera.")
            } else {
                event(.frame(nil, time: now, deviceID: input.device.uniqueID))
            }
        }
    }
}

final class PoseDetector {
    private let faceRequest = VNDetectFaceRectanglesRequest()
    private let bodyRequest = VNDetectHumanBodyPoseRequest()

    init() {
        faceRequest.revision = VNDetectFaceRectanglesRequestRevision3
    }

    func measure(in handler: VNImageRequestHandler, aspect: Double) throws -> PoseFeatures? {
        try handler.perform([faceRequest])
        let faces = faceRequest.results?.filter { face in
            face.confidence >= 0.5 && face.boundingBox.width * aspect >= 0.065
        }.sorted { $0.boundingBox.width > $1.boundingBox.width } ?? []
        guard let face = faces.first else { return nil }
        let box = face.boundingBox
        if faces.count > 1, faces[1].boundingBox.width > box.width * 0.72 { return nil }

        // The face stays usable when the camera cuts off the shoulders.
        var shoulderHeight: Double?
        if (try? handler.perform([bodyRequest])) != nil {
            shoulderHeight = bodyRequest.results?.compactMap { Self.shoulderHeight(from: $0, near: box) }.first
        }
        return PoseFeatures(
            faceHeight: Double(box.midY),
            faceWidth: Double(box.width) * aspect,
            pitch: face.pitch?.doubleValue,
            yaw: face.yaw?.doubleValue,
            shoulderHeight: shoulderHeight
        )
    }

    private static func shoulderHeight(from pose: VNHumanBodyPoseObservation, near face: CGRect) -> Double? {
        guard let points = try? pose.recognizedPoints(.torso) else { return nil }
        func point(_ name: VNHumanBodyPoseObservation.JointName) -> CGPoint? {
            guard let value = points[name], value.confidence >= 0.45,
                  (0.01...0.99).contains(value.x), (0.01...0.99).contains(value.y) else { return nil }
            return value.location
        }

        guard let left = point(.leftShoulder), let right = point(.rightShoulder) else { return nil }
        let width = abs(left.x - right.x)
        let centerX = (left.x + right.x) / 2
        let centerY = (left.y + right.y) / 2
        guard width >= face.width, abs(centerX - face.midX) <= width * 0.50,
              (face.midY - 2.4 * face.height...face.midY).contains(centerY) else { return nil }
        return Double(centerY)
    }
}
