//
//  ScannerViewController.swift
//  WeScan
//
//  Created by Boris Emorine on 2/8/18.
//  Copyright © 2018 WeTransfer. All rights reserved.
//

import UIKit
import AVFoundation

/// The `ScannerViewController` offers an interface to give feedback to the user regarding quadrilaterals that are detected. It also gives the user the opportunity to capture an image with a detected rectangle.
public final class ScannerViewController: UIViewController {
    
    private var captureSessionManager: CaptureSessionManager?
    private let videoPreviewLayer = AVCaptureVideoPreviewLayer()
    
    /// The view that shows the focus rectangle (when the user taps to focus, similar to the Camera app)
    private var focusRectangle: FocusRectangleView!
    
    /// The view that draws the detected rectangles.
    private let quadView = QuadrilateralView()

    private let passportGuide = CAShapeLayer()

    private var passportFrame: CGRect {
        let pageRatio = WeScanUI.passportRatio
        let widthFraction: CGFloat = 0.84
        let heightFraction: CGFloat = 0.8
        let bounds = videoPreviewLayer.bounds
        let width = min(bounds.width * widthFraction, bounds.height * heightFraction * pageRatio)
        let height = width / pageRatio

        return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
    }

    private func passportQuad(for image: UIImage) -> Quadrilateral {
        let bounds = videoPreviewLayer.bounds
        let scale = max(bounds.width / image.size.width, bounds.height / image.size.height)
        let width = passportFrame.width / scale
        let height = passportFrame.height / scale
        let left = (image.size.width - width) / 2
        let top = (image.size.height - height) / 2

        return Quadrilateral(topLeft: CGPoint(x: left, y: top),
                             topRight: CGPoint(x: left + width, y: top),
                             bottomRight: CGPoint(x: left + width, y: top + height),
                             bottomLeft: CGPoint(x: left, y: top + height))
    }
        
    /// Whether flash is enabled
    private var flashEnabled = false
    
    /// The original bar style that was set by the host app
    private var originalBarStyle: UIBarStyle?
    
    private lazy var shutterButton: ShutterButton = {
        let button = ShutterButton()
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(captureImage(_:)), for: .touchUpInside)
        return button
    }()
    
    private lazy var cancelButton: UIButton = {
        let button = UIButton()
        button.setTitle(WeScanUI.cancelButtonTitle, for: .normal)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(cancelImageScannerController), for: .touchUpInside)
        return button
    }()
    
    private lazy var autoScanButton: UIBarButtonItem = {
        let title = WeScanUI.autoLabel
        let button = UIBarButtonItem(title: title, style: .plain, target: self, action: #selector(toggleAutoScan))
        button.tintColor = .white
        
        return button
    }()
    
    private lazy var flashButton: UIBarButtonItem = {
        let image = UIImage(systemName: "bolt.fill", named: "flash", in: Bundle(for: ScannerViewController.self), compatibleWith: nil)
        let button = UIBarButtonItem(image: image, style: .plain, target: self, action: #selector(toggleFlash))
        button.tintColor = .white
        
        return button
    }()
    
    /// #162 (fnc): istruzione per l'utente durante la scansione (multi-riga centrata).
    private lazy var instructionLabel: UILabel = {
        let label = UILabel()
        if let text = WeScanUI.instructionText {
            label.text = text
        }
        label.textColor = .white
        label.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        label.textAlignment = .center
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 0.8
        label.layer.shadowRadius = 3.0
        label.layer.shadowOffset = CGSize(width: 0, height: 1)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()
    
    private lazy var activityIndicator: UIActivityIndicatorView = {
        let activityIndicator = UIActivityIndicatorView(style: .gray)
        activityIndicator.hidesWhenStopped = true
        activityIndicator.translatesAutoresizingMaskIntoConstraints = false
        return activityIndicator
    }()

    // MARK: - Life Cycle

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        
        title = WeScanUI.scanTitle
        navigationItem.backBarButtonItem = UIBarButtonItem(title: "", style: .plain, target: nil, action: nil)
        view.backgroundColor = UIColor.black
        
        setupViews()
        setupNavigationBar()
        setupConstraints()
        
        captureSessionManager = CaptureSessionManager(videoPreviewLayer: videoPreviewLayer, delegate: self)
        
        originalBarStyle = navigationController?.navigationBar.barStyle
        
        NotificationCenter.default.addObserver(self, selector: #selector(subjectAreaDidChange), name: Notification.Name.AVCaptureDeviceSubjectAreaDidChange, object: nil)
    }
    
    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        setNeedsStatusBarAppearanceUpdate()
        
        CaptureSession.current.isEditing = false
        if !WeScanUI.showsAutoScanControl {
            CaptureSession.current.isAutoScanEnabled = true
        }
        instructionLabel.text = WeScanUI.instructionText
        instructionLabel.isHidden = (WeScanUI.instructionText == nil)
        quadView.removeQuadrilateral()
        captureSessionManager?.start()
        UIApplication.shared.isIdleTimerDisabled = true
        
        if !(navigationController is ImageScannerController) {
            navigationController?.navigationBar.barStyle = .blackTranslucent
        }
    }
    
    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        
        videoPreviewLayer.frame = view.layer.bounds
        if WeScanUI.isPassportCapture {
            passportGuide.frame = videoPreviewLayer.frame
            passportGuide.path = UIBezierPath(rect: passportFrame).cgPath
        }
    }
    
    override public func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = false
        
        if !(navigationController is ImageScannerController) {
            navigationController?.navigationBar.isTranslucent = false
            navigationController?.navigationBar.barStyle = originalBarStyle ?? .default
        }
        captureSessionManager?.stop()
        guard let device = AVCaptureDevice.default(for: AVMediaType.video) else { return }
        if device.torchMode == .on {
            toggleFlash()
        }
    }
    
    // MARK: - Setups
    
    private func setupViews() {
        view.backgroundColor = .darkGray
        view.layer.addSublayer(videoPreviewLayer)
        quadView.translatesAutoresizingMaskIntoConstraints = false
        quadView.editable = false
        // #162 (fnc): bordo ad alto contrasto stile VisionKit, parametrizzato.
        quadView.strokeColor = WeScanUI.quadStrokeColor.cgColor
        quadView.strokeLineWidth = WeScanUI.scanStrokeLineWidth
        instructionLabel.isHidden = (WeScanUI.instructionText == nil)
        view.addSubview(quadView)
        if WeScanUI.isPassportCapture {
            passportGuide.fillColor = UIColor.clear.cgColor
            passportGuide.strokeColor = UIColor.white.cgColor
            passportGuide.lineWidth = WeScanUI.scanStrokeLineWidth
            view.layer.addSublayer(passportGuide)
        }
        view.addSubview(cancelButton)
        view.addSubview(shutterButton)
        view.addSubview(activityIndicator)
        view.addSubview(instructionLabel)
    }
    
    private func setupNavigationBar() {
        // #1 (fnc): the torch command can be removed by the host app. The default
        // keeps the previous behaviour of every existing consumer of the fork.
        if WeScanUI.showsFlashControl {
            navigationItem.setLeftBarButton(flashButton, animated: false)

            if UIImagePickerController.isFlashAvailable(for: .rear) == false {
                let flashOffImage = UIImage(systemName: "bolt.slash.fill", named: "flashUnavailable", in: Bundle(for: ScannerViewController.self), compatibleWith: nil)
                flashButton.image = flashOffImage
                flashButton.tintColor = UIColor.lightGray
            }
        }

        if WeScanUI.showsAutoScanControl {
            navigationItem.setRightBarButton(autoScanButton, animated: false)
        } else {
            navigationItem.setRightBarButton(nil, animated: false)
        }
    }
    
    private func setupConstraints() {
        var quadViewConstraints = [NSLayoutConstraint]()
        var cancelButtonConstraints = [NSLayoutConstraint]()
        var shutterButtonConstraints = [NSLayoutConstraint]()
        var activityIndicatorConstraints = [NSLayoutConstraint]()
        var instructionLabelConstraints = [NSLayoutConstraint]()
        
        instructionLabelConstraints = [
            instructionLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            instructionLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 20.0),
            instructionLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -20.0)
        ]
        
        quadViewConstraints = [
            quadView.topAnchor.constraint(equalTo: view.topAnchor),
            view.bottomAnchor.constraint(equalTo: quadView.bottomAnchor),
            view.trailingAnchor.constraint(equalTo: quadView.trailingAnchor),
            quadView.leadingAnchor.constraint(equalTo: view.leadingAnchor)
        ]
        
        shutterButtonConstraints = [
            shutterButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            shutterButton.widthAnchor.constraint(equalToConstant: 65.0),
            shutterButton.heightAnchor.constraint(equalToConstant: 65.0)
        ]
        
        activityIndicatorConstraints = [
            activityIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            activityIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ]
        
        if #available(iOS 11.0, *) {
            cancelButtonConstraints = [
                cancelButton.leftAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leftAnchor, constant: 24.0),
                view.safeAreaLayoutGuide.bottomAnchor.constraint(equalTo: cancelButton.bottomAnchor, constant: (65.0 / 2) - 10.0)
            ]
            
            instructionLabelConstraints.append(view.safeAreaLayoutGuide.bottomAnchor.constraint(equalTo: instructionLabel.bottomAnchor, constant: 92.0))
            
            let shutterButtonBottomConstraint = view.safeAreaLayoutGuide.bottomAnchor.constraint(equalTo: shutterButton.bottomAnchor, constant: 8.0)
            shutterButtonConstraints.append(shutterButtonBottomConstraint)
        } else {
            cancelButtonConstraints = [
                cancelButton.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 24.0),
                view.bottomAnchor.constraint(equalTo: cancelButton.bottomAnchor, constant: (65.0 / 2) - 10.0)
            ]
            
            instructionLabelConstraints.append(view.bottomAnchor.constraint(equalTo: instructionLabel.bottomAnchor, constant: 100.0))
            
            let shutterButtonBottomConstraint = view.bottomAnchor.constraint(equalTo: shutterButton.bottomAnchor, constant: 8.0)
            shutterButtonConstraints.append(shutterButtonBottomConstraint)
        }
        
        NSLayoutConstraint.activate(quadViewConstraints + cancelButtonConstraints + shutterButtonConstraints + activityIndicatorConstraints + instructionLabelConstraints)
    }
    
    // MARK: - Tap to Focus
    
    /// Called when the AVCaptureDevice detects that the subject area has changed significantly. When it's called, we reset the focus so the camera is no longer out of focus.
    @objc private func subjectAreaDidChange() {
        guard !CaptureSession.current.isEditing else { return }
        // Non-fatal: a transient lock contention during start/stop must never abort the scan.
        try? CaptureSession.current.resetFocusToAuto()
        CaptureSession.current.removeFocusRectangleIfNeeded(focusRectangle, animated: true)
    }
    
    override public func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        
        guard !CaptureSession.current.isEditing, let touch = touches.first else { return }
        let touchPoint = touch.location(in: view)
        let convertedTouchPoint: CGPoint = videoPreviewLayer.captureDevicePointConverted(fromLayerPoint: touchPoint)
        
        CaptureSession.current.removeFocusRectangleIfNeeded(focusRectangle, animated: false)
        
        focusRectangle = FocusRectangleView(touchPoint: touchPoint)
        view.addSubview(focusRectangle)
        
        try? CaptureSession.current.setFocusPointToTapPoint(convertedTouchPoint)
    }
    
    // MARK: - Actions
    
    @objc private func captureImage(_ sender: UIButton) {
        shutterButton.isUserInteractionEnabled = false
        if captureSessionManager?.capturePhoto() == true {
            (navigationController as? ImageScannerController)?.flashToBlack()
        } else {
            shutterButton.isUserInteractionEnabled = true
        }
    }
    
    @objc private func toggleAutoScan() {
        if CaptureSession.current.isAutoScanEnabled {
            CaptureSession.current.isAutoScanEnabled = false
            autoScanButton.title = WeScanUI.manualLabel
        } else {
            CaptureSession.current.isAutoScanEnabled = true
            autoScanButton.title = WeScanUI.autoLabel
        }
    }
    
    @objc private func toggleFlash() {
        let state = CaptureSession.current.toggleFlash()
        
        let flashImage = UIImage(systemName: "bolt.fill", named: "flash", in: Bundle(for: ScannerViewController.self), compatibleWith: nil)
        let flashOffImage = UIImage(systemName: "bolt.slash.fill", named: "flashUnavailable", in: Bundle(for: ScannerViewController.self), compatibleWith: nil)
        
        switch state {
        case .on:
            flashEnabled = true
            flashButton.image = flashImage
            flashButton.tintColor = .yellow
        case .off:
            flashEnabled = false
            flashButton.image = flashImage
            flashButton.tintColor = .white
        case .unknown, .unavailable:
            flashEnabled = false
            flashButton.image = flashOffImage
            flashButton.tintColor = UIColor.lightGray
        }
    }
    
    @objc private func cancelImageScannerController() {
        guard let imageScannerController = navigationController as? ImageScannerController else { return }
        imageScannerController.imageScannerDelegate?.imageScannerControllerDidCancel(imageScannerController)
    }
    
}

extension ScannerViewController: RectangleDetectionDelegateProtocol {
    func captureSessionManager(_ captureSessionManager: CaptureSessionManager, didFailWithError error: Error) {
        
        activityIndicator.stopAnimating()
        shutterButton.isUserInteractionEnabled = true
        
        guard let imageScannerController = navigationController as? ImageScannerController else { return }
        imageScannerController.imageScannerDelegate?.imageScannerController(imageScannerController, didFailWithError: error)
    }
    
    func didStartCapturingPicture(for captureSessionManager: CaptureSessionManager) {
        activityIndicator.startAnimating()
        captureSessionManager.stop()
        shutterButton.isUserInteractionEnabled = false
    }
    
    func captureSessionManager(_ captureSessionManager: CaptureSessionManager, didCapturePicture picture: UIImage, withQuad quad: Quadrilateral?) {
        activityIndicator.stopAnimating()

        // #1 (fnc): one tap (manual or automatic) leads straight to the review.
        // The crop is computed here with the same geometry the corner editor used,
        // so orientation, crop and enhanced image are unchanged; when no quad was
        // detected the default rectangle is used, as the editor did before.
        let image = picture.applyingPortraitOrientation()
        do {
            // Vision can detect the entire open booklet instead of the data page.
            let page: Quadrilateral?
            if WeScanUI.isPassportCapture {
                if !WeScanUI.isPassportManual, let detected = quad,
                   WeScanUI.isPassportPage(detected, in: image.size, isSensorFrame: false) {
                    page = detected
                } else {
                    page = passportQuad(for: image)
                }
            } else {
                page = quad
            }
            let results = try ImageScannerResults.build(image: image, quad: page)
            navigationController?.pushViewController(ReviewViewController(results: results), animated: false)
        } catch {
            if let imageScannerController = navigationController as? ImageScannerController {
                imageScannerController.imageScannerDelegate?.imageScannerController(imageScannerController, didFailWithError: error)
            }
        }

        shutterButton.isUserInteractionEnabled = true
    }
    
    func captureSessionManager(_ captureSessionManager: CaptureSessionManager, didDetectQuad quad: Quadrilateral?, _ imageSize: CGSize) {
        if WeScanUI.isPassportManual {
            return
        }

        guard let quad = quad else {
            // If no quad has been detected, we remove the currently displayed on on the quadView.
            quadView.removeQuadrilateral()
            return
        }
        
        let portraitImageSize = CGSize(width: imageSize.height, height: imageSize.width)
        
        let scaleTransform = CGAffineTransform.scaleTransform(forSize: portraitImageSize, aspectFillInSize: quadView.bounds.size)
        let scaledImageSize = imageSize.applying(scaleTransform)
        
        let rotationTransform = CGAffineTransform(rotationAngle: CGFloat.pi / 2.0)

        let imageBounds = CGRect(origin: .zero, size: scaledImageSize).applying(rotationTransform)

        let translationTransform = CGAffineTransform.translateTransform(fromCenterOfRect: imageBounds, toCenterOfRect: quadView.bounds)
        
        let transforms = [scaleTransform, rotationTransform, translationTransform]
        
        let transformedQuad = quad.applyTransforms(transforms)
        
        // #162 (fnc): il live overlay deve seguire il feed in tempo reale;
        // l'animazione implicita di 0.2s ripartiva a ogni frame e restava
        // costantemente indietro rispetto al movimento del documento.
        quadView.drawQuadrilateral(quad: transformedQuad, animated: false)
    }
    
}
