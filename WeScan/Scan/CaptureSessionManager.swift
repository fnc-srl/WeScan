//
//  CaptureManager.swift
//  WeScan
//
//  Created by Boris Emorine on 2/8/18.
//  Copyright © 2018 WeTransfer. All rights reserved.
//

import Foundation
import CoreMotion
import AVFoundation
import CoreImage

/// A set of functions that inform the delegate object of the state of the detection.
protocol RectangleDetectionDelegateProtocol: NSObjectProtocol {
    
    /// Called when the capture of a picture has started.
    ///
    /// - Parameters:
    ///   - captureSessionManager: The `CaptureSessionManager` instance that started capturing a picture.
    func didStartCapturingPicture(for captureSessionManager: CaptureSessionManager)
    
    /// Called when a quadrilateral has been detected.
    /// - Parameters:
    ///   - captureSessionManager: The `CaptureSessionManager` instance that has detected a quadrilateral.
    ///   - quad: The detected quadrilateral in the coordinates of the image.
    ///   - imageSize: The size of the image the quadrilateral has been detected on.
    func captureSessionManager(_ captureSessionManager: CaptureSessionManager, didDetectQuad quad: Quadrilateral?, _ imageSize: CGSize)
    
    /// Called when a picture with or without a quadrilateral has been captured.
    ///
    /// - Parameters:
    ///   - captureSessionManager: The `CaptureSessionManager` instance that has captured a picture.
    ///   - picture: The picture that has been captured.
    ///   - quad: The quadrilateral that was detected in the picture's coordinates if any.
    func captureSessionManager(_ captureSessionManager: CaptureSessionManager, didCapturePicture picture: UIImage, withQuad quad: Quadrilateral?)
    
    /// Called when an error occured with the capture session manager.
    /// - Parameters:
    ///   - captureSessionManager: The `CaptureSessionManager` that encountered an error.
    ///   - error: The encountered error.
    func captureSessionManager(_ captureSessionManager: CaptureSessionManager, didFailWithError error: Error)
}

/// The CaptureSessionManager is responsible for setting up and managing the AVCaptureSession and the functions related to capturing.
final class CaptureSessionManager: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    
    private let videoPreviewLayer: AVCaptureVideoPreviewLayer
    private let captureSession = AVCaptureSession()
    /// Shared serial queue across scanner instances so a previous session's `stopRunning()`
    /// always finishes before a chained next-side scan calls `startRunning()`.
    private static let sessionQueue = DispatchQueue(label: "wescan_capture_session_queue")
    private let captureStateLock = NSLock()
    private let rectangleFunnel = RectangleFeaturesFunnel()
    weak var delegate: RectangleDetectionDelegateProtocol?
    private var displayedRectangleResult: RectangleDetectorResult?
    private var photoOutput = AVCapturePhotoOutput()
    
    /// Whether the CaptureSessionManager should be detecting quadrilaterals.
    private var isDetecting = true
    
    /// True while a single `AVCapturePhotoOutput.capturePhoto` request is in flight.
    /// Prevents concurrent auto-scan frames (or simultaneous shutter tap) from queueing
    /// a second photo that fails with `AVErrorSessionNotRunning` when the first stops the session.
    private var isCapturingPhoto = false
    
    /// The number of times no rectangles have been found in a row.
    private var noRectangleCount = 0
    
    /// #162 (fnc): ultima rilevazione grezza (non smussata), riferimento per il
    /// conteggio di stabilita' dell'auto-scatto.
    private var lastDetectedQuad: Quadrilateral?
    
    /// The minimum number of time required by `noRectangleCount` to validate that no rectangles have been found.
    private let noRectangleThreshold = 3
    
    // MARK: Life Cycle
    
    init?(videoPreviewLayer: AVCaptureVideoPreviewLayer, delegate: RectangleDetectionDelegateProtocol? = nil) {
        self.videoPreviewLayer = videoPreviewLayer
        
        if delegate != nil {
            self.delegate = delegate
        }
        
        super.init()
        
        guard let device = AVCaptureDevice.default(for: AVMediaType.video) else {
            let error = ImageScannerControllerError.inputDevice
            delegate?.captureSessionManager(self, didFailWithError: error)
            return nil
        }
        CaptureSession.current.device = device
        
        captureSession.beginConfiguration()
        
        let photoPreset = AVCaptureSession.Preset.photo
        
        if captureSession.canSetSessionPreset(photoPreset) {
            captureSession.sessionPreset = photoPreset
        }
        
        photoOutput.isHighResolutionCaptureEnabled = true
        
        let videoOutput = AVCaptureVideoDataOutput()
        videoOutput.alwaysDiscardsLateVideoFrames = true
        
        defer {
            captureSession.commitConfiguration()
        }
        
        guard let deviceInput = try? AVCaptureDeviceInput(device: device),
            captureSession.canAddInput(deviceInput),
            captureSession.canAddOutput(photoOutput),
            captureSession.canAddOutput(videoOutput) else {
                let error = ImageScannerControllerError.inputDevice
                delegate?.captureSessionManager(self, didFailWithError: error)
                return nil
        }
        
        if (try? device.lockForConfiguration()) != nil {
            device.isSubjectAreaChangeMonitoringEnabled = true
            device.unlockForConfiguration()
        }
        
        captureSession.addInput(deviceInput)
        captureSession.addOutput(photoOutput)
        captureSession.addOutput(videoOutput)
        
        videoPreviewLayer.session = captureSession
        videoPreviewLayer.videoGravity = .resizeAspectFill
        
        videoOutput.setSampleBufferDelegate(self, queue: DispatchQueue(label: "video_ouput_queue", qos: .userInteractive))
    }
    
    // MARK: Capture Session Life Cycle
    
    /// Starts the camera and detecting quadrilaterals.
    internal func start() {
        let authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
        
        switch authorizationStatus {
        case .authorized:
            captureStateLock.lock()
            isCapturingPhoto = false
            isDetecting = true
            captureStateLock.unlock()
            rectangleFunnel.currentAutoScanPassCount = 0
            lastDetectedQuad = nil
            CaptureSessionManager.sessionQueue.async { [captureSession] in
                if !captureSession.isRunning {
                    captureSession.startRunning()
                }
            }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: AVMediaType.video, completionHandler: { (_) in
                DispatchQueue.main.async { [weak self] in
                    self?.start()
                }
            })
        default:
            let error = ImageScannerControllerError.authorization
            delegate?.captureSessionManager(self, didFailWithError: error)
        }
    }
    
    internal func stop() {
        captureStateLock.lock()
        isDetecting = false
        captureStateLock.unlock()
        CaptureSessionManager.sessionQueue.async { [captureSession] in
            if captureSession.isRunning {
                captureSession.stopRunning()
            }
        }
    }
    
    @discardableResult
    internal func capturePhoto() -> Bool {
        captureStateLock.lock()
        if isCapturingPhoto || CaptureSession.current.isEditing {
            captureStateLock.unlock()
            return false
        }
        guard captureSession.isRunning,
              let connection = photoOutput.connection(with: .video),
              connection.isEnabled,
              connection.isActive else {
            // Session still warming up on startRunning(): do not abort the scanner.
            captureStateLock.unlock()
            return false
        }
        isCapturingPhoto = true
        isDetecting = false
        captureStateLock.unlock()

        rectangleFunnel.currentAutoScanPassCount = 0
        CaptureSession.current.setImageOrientation()
        let photoSettings = AVCapturePhotoSettings()
        photoSettings.isHighResolutionPhotoEnabled = photoOutput.isHighResolutionCaptureEnabled
        photoSettings.isAutoStillImageStabilizationEnabled = true
        photoOutput.capturePhoto(with: photoSettings, delegate: self)
        return true
    }
    
    // MARK: - AVCaptureVideoDataOutputSampleBufferDelegate
    
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        captureStateLock.lock()
        let shouldDetect = isDetecting && !isCapturingPhoto
        captureStateLock.unlock()
        guard shouldDetect,
            let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        let imageSize = CGSize(width: CVPixelBufferGetWidth(pixelBuffer), height: CVPixelBufferGetHeight(pixelBuffer))

        if #available(iOS 11.0, *) {
            VisionRectangleDetector.rectangle(forPixelBuffer: pixelBuffer) { (rectangle) in
                self.processRectangle(rectangle: rectangle, imageSize: imageSize)
            }
        } else {
            let finalImage = CIImage(cvPixelBuffer: pixelBuffer)
            CIRectangleDetector.rectangle(forImage: finalImage) { (rectangle) in
                self.processRectangle(rectangle: rectangle, imageSize: imageSize)
            }
        }
    }
    
    private func processRectangle(rectangle: Quadrilateral?, imageSize: CGSize) {
        if WeScanUI.isPassportManual {
            return
        }

        if WeScanUI.isPassportCapture {
            guard let page = rectangle, WeScanUI.isPassportPage(page, in: imageSize, isSensorFrame: true) else {
                rectangleFunnel.currentAutoScanPassCount = 0
                lastDetectedQuad = nil
                displayedRectangleResult = nil
                DispatchQueue.main.async { [weak self] in
                    guard let manager = self else {
                        return
                    }

                    manager.delegate?.captureSessionManager(manager, didDetectQuad: nil, imageSize)
                }

                return
            }
        }

        if let rectangle = rectangle {
            
            self.noRectangleCount = 0
            
            // #162 (fnc): l'overlay segue direttamente l'ultima rilevazione con
            // smoothing esponenziale sui vertici. Il funnel storico aggiorna il
            // rettangolo mostrato solo a salti (vincitore tra le ultime 8
            // osservazioni, nessun refresh sotto i 6px), quindi il bordo pareva
            // congelarsi prima dello scatto. Il funnel resta responsabile del
            // solo conteggio di stabilita' per l'auto-scatto.
            let smoothed = self.smoothedQuad(from: rectangle, imageSize: imageSize)
            self.lastDetectedQuad = rectangle
            self.displayRectangleResult(rectangleResult: RectangleDetectorResult(rectangle: smoothed, imageSize: imageSize))
            
            self.rectangleFunnel.add(rectangle, currentlyDisplayedRectangle: self.lastDetectedQuad) { [weak self] (result, rectangle) in
                
                guard let strongSelf = self else {
                    return
                }
                
                if result == .showAndAutoScan, !WeScanUI.isPassportManual,
                   CaptureSession.current.isAutoScanEnabled, !CaptureSession.current.isEditing {
                    strongSelf.capturePhoto()
                }
            }
            
        } else {
            
            DispatchQueue.main.async { [weak self] in
                guard let strongSelf = self else {
                    return
                }
                strongSelf.noRectangleCount += 1
                
                if strongSelf.noRectangleCount > strongSelf.noRectangleThreshold {
                    // Reset the currentAutoScanPassCount, so the threshold is restarted the next time a rectangle is found
                    strongSelf.rectangleFunnel.currentAutoScanPassCount = 0
                    strongSelf.lastDetectedQuad = nil
                    
                    // Remove the currently displayed rectangle as no rectangles are being found anymore
                    strongSelf.displayedRectangleResult = nil
                    strongSelf.delegate?.captureSessionManager(strongSelf, didDetectQuad: nil, imageSize)
                }
            }
            return
            
        }
    }
    
    /// #162 (fnc): media esponenziale sui 4 vertici per un overlay fluido.
    /// Se un vertice si sposta oltre il 12% della dimensione minima (movimento
    /// rapido o documento appena agganciato) aggiorna senza smoothing, per
    /// evitare l'effetto elastico.
    private func smoothedQuad(from newQuad: Quadrilateral, imageSize: CGSize) -> Quadrilateral {
        guard let previous = displayedRectangleResult?.rectangle else {
            return newQuad
        }
        
        let jumpThreshold = 0.12 * min(imageSize.width, imageSize.height)
        // #162 (fnc): alpha alto = inseguimento reattivo; 0.65 aggiunge solo
        // un minimo di smorzamento sul tremolio senza ritardo percettibile.
        let alpha: CGFloat = 0.65
        
        func smoothedPoint(from previousPoint: CGPoint, to newPoint: CGPoint) -> CGPoint {
            if previousPoint.distanceTo(point: newPoint) > jumpThreshold {
                return newPoint
            }
            return CGPoint(x: previousPoint.x + (newPoint.x - previousPoint.x) * alpha,
                           y: previousPoint.y + (newPoint.y - previousPoint.y) * alpha)
        }
        
        return Quadrilateral(topLeft: smoothedPoint(from: previous.topLeft, to: newQuad.topLeft),
                             topRight: smoothedPoint(from: previous.topRight, to: newQuad.topRight),
                             bottomRight: smoothedPoint(from: previous.bottomRight, to: newQuad.bottomRight),
                             bottomLeft: smoothedPoint(from: previous.bottomLeft, to: newQuad.bottomLeft))
    }
    
    @discardableResult private func displayRectangleResult(rectangleResult: RectangleDetectorResult) -> Quadrilateral {
        displayedRectangleResult = rectangleResult
        
        let quad = rectangleResult.rectangle.toCartesian(withHeight: rectangleResult.imageSize.height)
        
        DispatchQueue.main.async { [weak self] in
            guard let strongSelf = self else {
                return
            }
            
            strongSelf.delegate?.captureSessionManager(strongSelf, didDetectQuad: quad, rectangleResult.imageSize)
        }
        
        return quad
    }
    
}

extension CaptureSessionManager: AVCapturePhotoCaptureDelegate {

    // swiftlint:disable function_parameter_count
    func photoOutput(_ captureOutput: AVCapturePhotoOutput, didFinishProcessingPhoto photoSampleBuffer: CMSampleBuffer?, previewPhoto previewPhotoSampleBuffer: CMSampleBuffer?, resolvedSettings: AVCaptureResolvedPhotoSettings, bracketSettings: AVCaptureBracketedStillImageSettings?, error: Error?) {
        if let error = error {
            guard !CaptureSession.current.isEditing else { return }
            captureStateLock.lock()
            isCapturingPhoto = false
            captureStateLock.unlock()
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.delegate?.captureSessionManager(self, didFailWithError: error)
            }
            return
        }
        
        captureStateLock.lock()
        isDetecting = false
        captureStateLock.unlock()
        rectangleFunnel.currentAutoScanPassCount = 0
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.delegate?.didStartCapturingPicture(for: self)
        }
        
        if let sampleBuffer = photoSampleBuffer,
            let imageData = AVCapturePhotoOutput.jpegPhotoDataRepresentation(forJPEGSampleBuffer: sampleBuffer, previewPhotoSampleBuffer: nil) {
            completeImageCapture(with: imageData)
        } else {
            captureStateLock.lock()
            isCapturingPhoto = false
            captureStateLock.unlock()
            let error = ImageScannerControllerError.capture
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.delegate?.captureSessionManager(self, didFailWithError: error)
            }
            return
        }
        
    }
    
    @available(iOS 11.0, *)
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error = error {
            guard !CaptureSession.current.isEditing else { return }
            captureStateLock.lock()
            isCapturingPhoto = false
            captureStateLock.unlock()
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.delegate?.captureSessionManager(self, didFailWithError: error)
            }
            return
        }
        
        captureStateLock.lock()
        isDetecting = false
        captureStateLock.unlock()
        rectangleFunnel.currentAutoScanPassCount = 0
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.delegate?.didStartCapturingPicture(for: self)
        }
        
        if let imageData = photo.fileDataRepresentation() {
            completeImageCapture(with: imageData)
        } else {
            captureStateLock.lock()
            isCapturingPhoto = false
            captureStateLock.unlock()
            let error = ImageScannerControllerError.capture
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.delegate?.captureSessionManager(self, didFailWithError: error)
            }
            return
        }
    }
    
    /// Completes the image capture by processing the image, and passing it to the delegate object.
    /// This function is necessary because the capture functions for iOS 10 and 11 are decoupled.
    private func completeImageCapture(with imageData: Data) {
        DispatchQueue.global(qos: .background).async { [weak self] in
            CaptureSession.current.isEditing = true
            guard let image = UIImage(data: imageData) else {
                CaptureSession.current.isEditing = false
                if let strongSelf = self {
                    strongSelf.captureStateLock.lock()
                    strongSelf.isCapturingPhoto = false
                    strongSelf.captureStateLock.unlock()
                }
                let error = ImageScannerControllerError.capture
                DispatchQueue.main.async {
                    guard let strongSelf = self else {
                        return
                    }
                    strongSelf.delegate?.captureSessionManager(strongSelf, didFailWithError: error)
                }
                return
            }
            
            // #162 (fnc): il ritaglio deve corrispondere alla foto appena
            // scattata. Il vecchio percorso riusava l'ultimo rettangolo del
            // preview video, che poteva essere stantio rispetto alla foto
            // (risultato: area selezionata traslata). Rileva il rettangolo
            // direttamente sulla foto ad alta risoluzione, nelle stesse
            // coordinate portrait usate da EditScanViewController; il preview
            // resta solo come fallback se la rilevazione fallisce.
            var quad: Quadrilateral?
            if #available(iOS 11.0, *) {
                quad = CaptureSessionManager.freshQuad(onCapturedImage: image)
            }
            
            if quad == nil {
                var angle: CGFloat = 0.0
                
                switch image.imageOrientation {
                case .right:
                    angle = CGFloat.pi / 2
                case .up:
                    angle = CGFloat.pi
                default:
                    break
                }
                
                if let displayedRectangleResult = self?.displayedRectangleResult {
                    quad = self?.displayRectangleResult(rectangleResult: displayedRectangleResult)
                    quad = quad?.scale(displayedRectangleResult.imageSize, image.size, withRotationAngle: angle)
                }
            }
            
            DispatchQueue.main.async {
                guard let strongSelf = self else {
                    return
                }
                strongSelf.delegate?.captureSessionManager(strongSelf, didCapturePicture: image, withQuad: quad)
            }
        }
    }
    
    /// #162 (fnc): rileva il rettangolo sulla foto scattata, ruotata in
    /// portrait esattamente come fara' EditScanViewController, cosi' le
    /// coordinate del quad combaciano con quelle dell'immagine editabile.
    @available(iOS 11.0, *)
    private static func freshQuad(onCapturedImage image: UIImage) -> Quadrilateral? {
        let portraitImage = image.applyingPortraitOrientation()
        guard let ciImage = CIImage(image: portraitImage) else { return nil }
        
        var detected: Quadrilateral?
        let semaphore = DispatchSemaphore(value: 0)
        VisionRectangleDetector.rectangle(forImage: ciImage) { quad in
            // Coordinate Vision (origine in basso a sinistra) -> cartesianhe.
            detected = quad?.toCartesian(withHeight: ciImage.extent.height)
            semaphore.signal()
        }
        semaphore.wait()
        return detected
    }
}

/// Data structure representing the result of the detection of a quadrilateral.
private struct RectangleDetectorResult {
    
    /// The detected quadrilateral.
    let rectangle: Quadrilateral
    
    /// The size of the image the quadrilateral was detected on.
    let imageSize: CGSize
    
}
