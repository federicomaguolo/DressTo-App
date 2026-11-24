@preconcurrency import AVFoundation
import Foundation
import Observation
import UIKit

/// Owns the AVCaptureSession on its own serial queue and delivers photos via async/await.
nonisolated final class CaptureSessionManager: NSObject, @unchecked Sendable, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "wardrobe.camera.session", qos: .userInitiated)
    private var isConfigured = false
    private var device: AVCaptureDevice?
    private var continuation: CheckedContinuation<Data?, Never>?

    var hasFlash: Bool { device?.hasFlash ?? false }

    /// Configures (once) and starts the session. Returns false when no camera is available.
    func start() async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            queue.async {
                if !self.isConfigured {
                    guard self.configure() else { cont.resume(returning: false); return }
                }
                if !self.session.isRunning { self.session.startRunning() }
                cont.resume(returning: true)
            }
        }
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func configure() -> Bool {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        session.sessionPreset = .photo
        if session.canAddInput(input) { session.addInput(input) }
        if session.canAddOutput(output) { session.addOutput(output) }
        output.maxPhotoQualityPrioritization = .quality
        session.commitConfiguration()
        if (try? device.lockForConfiguration()) != nil {
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            device.unlockForConfiguration()
        }
        self.device = device
        isConfigured = true
        return true
    }

    /// Captures a still photo (HEIC/JPEG data with orientation metadata).
    func capture(flash: AVCaptureDevice.FlashMode) async -> Data? {
        await withCheckedContinuation { (cont: CheckedContinuation<Data?, Never>) in
            queue.async {
                guard self.session.isRunning, self.continuation == nil else { cont.resume(returning: nil); return }
                self.continuation = cont
                let settings = AVCapturePhotoSettings()
                if self.output.supportedFlashModes.contains(flash) { settings.flashMode = flash }
                settings.photoQualityPrioritization = .balanced
                if let connection = self.output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
                    connection.videoRotationAngle = 90   // portrait
                }
                self.output.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
        let data = error == nil ? photo.fileDataRepresentation() : nil
        queue.async {
            self.continuation?.resume(returning: data)
            self.continuation = nil
        }
    }
}

/// SwiftUI-facing camera state.
@MainActor
@Observable
final class CameraModel {
    enum Status: Equatable { case idle, requesting, running, denied, unavailable }

    private(set) var status: Status = .idle
    var flash: AVCaptureDevice.FlashMode = .off
    private(set) var isCapturing = false
    let manager = CaptureSessionManager()

    var hasFlash: Bool { manager.hasFlash }

    func start() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            status = .requesting
            guard await AVCaptureDevice.requestAccess(for: .video) else { status = .denied; return }
        default:
            status = .denied
            return
        }
        status = await manager.start() ? .running : .unavailable
    }

    func stop() {
        manager.stop()
        if status == .running { status = .idle }
    }

    func capture() async -> Data? {
        guard status == .running, !isCapturing else { return nil }
        isCapturing = true
        defer { isCapturing = false }
        return await manager.capture(flash: flash)
    }
}
