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

    private let guideMaskLayer = CAShapeLayer()
    private let guideBorderLayer = CAShapeLayer()
    private var hintWorkItem: DispatchWorkItem?

    private var showsFramingGuide: Bool {
        return WeScanUI.isPassportCapture || WeScanUI.normalizesCardOrientation
    }

    private var framingGuideFrame: CGRect {
        let ratio: CGFloat = WeScanUI.isPassportCapture ? WeScanUI.passportRatio : (85.60 / 53.98)
        let widthFraction: CGFloat = 0.84
        let heightFraction: CGFloat = 0.8
        let bounds = videoPreviewLayer.bounds
        let width = min(bounds.width * widthFraction, bounds.height * heightFraction * ratio)
        let height = width / ratio

        return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
    }

    private var passportFrame: CGRect {
        return framingGuideFrame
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
    
    private static let brandAccent = UIColor(red: 1.0, green: 0.757, blue: 0.027, alpha: 1.0)

    private lazy var closeBarButton: UIBarButtonItem = {
        let button = UIBarButtonItem(title: "✕", style: .plain, target: self, action: #selector(cancelImageScannerController))
        button.tintColor = .white
        button.accessibilityLabel = WeScanUI.cancelButtonTitle
        return button
    }()

    private lazy var surfaceHintLabel: UILabel = {
        let label = UILabel()
        label.text = "Appoggia il documento su una superficie scura"
        label.textColor = UIColor.white.withAlphaComponent(0.84)
        label.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        label.textAlignment = .center
        label.numberOfLines = 0
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 0.8
        label.layer.shadowRadius = 3.0
        label.layer.shadowOffset = CGSize(width: 0, height: 1)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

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
    
    /// Pill bianca semitrasparente centrata nel riquadro per gli hint dinamici.
    private lazy var hintPillView: UIView = {
        let container = UIView()
        container.backgroundColor = UIColor.white.withAlphaComponent(0.86)
        container.layer.cornerRadius = 16.0
        container.clipsToBounds = true
        container.isUserInteractionEnabled = false
        container.isHidden = true
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(hintPillLabel)
        NSLayoutConstraint.activate([
            hintPillLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 14.0),
            hintPillLabel.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14.0),
            hintPillLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20.0),
            hintPillLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20.0)
        ])
        return container
    }()

    private lazy var hintPillLabel: UILabel = {
        let label = UILabel()
        label.textColor = UIColor(white: 0.08, alpha: 1.0)
        label.font = UIFont.systemFont(ofSize: 16, weight: .medium)
        label.textAlignment = .center
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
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
        if let text = WeScanUI.instructionText {
            instructionLabel.attributedText = styledInstruction(text)
            instructionLabel.isHidden = false
        } else {
            instructionLabel.attributedText = nil
            instructionLabel.isHidden = true
        }
        hideHintPill()
        if !WeScanUI.isPassportManual {
            scheduleDarkSurfaceHint()
        }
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
        if showsFramingGuide {
            let bounds = videoPreviewLayer.bounds
            let guideRect = framingGuideFrame
            let roundedGuide = UIBezierPath(roundedRect: guideRect, cornerRadius: 16.0)

            let maskPath = UIBezierPath(rect: bounds)
            maskPath.append(roundedGuide)
            guideMaskLayer.frame = videoPreviewLayer.frame
            guideMaskLayer.path = maskPath.cgPath

            guideBorderLayer.frame = videoPreviewLayer.frame
            guideBorderLayer.path = roundedGuide.cgPath
        }
    }
    
    override public func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = false
        hideHintPill()
        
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
        if showsFramingGuide {
            guideMaskLayer.fillRule = .evenOdd
            guideMaskLayer.fillColor = UIColor.black.withAlphaComponent(0.42).cgColor
            view.layer.addSublayer(guideMaskLayer)

            guideBorderLayer.fillColor = UIColor.clear.cgColor
            guideBorderLayer.strokeColor = UIColor.white.cgColor
            guideBorderLayer.lineWidth = WeScanUI.scanStrokeLineWidth
            view.layer.addSublayer(guideBorderLayer)
        }
        view.addSubview(quadView)
        view.addSubview(hintPillView)
        view.addSubview(shutterButton)
        view.addSubview(surfaceHintLabel)
        view.addSubview(activityIndicator)
        view.addSubview(instructionLabel)
    }
    
    private func setupNavigationBar() {
        // #1 (fnc): the torch command can be removed by the host app. When hidden,
        // place the close action (✕) in the top-left navigation bar instead of bottom-left.
        if WeScanUI.showsFlashControl {
            navigationItem.setLeftBarButton(flashButton, animated: false)

            if UIImagePickerController.isFlashAvailable(for: .rear) == false {
                let flashOffImage = UIImage(systemName: "bolt.slash.fill", named: "flashUnavailable", in: Bundle(for: ScannerViewController.self), compatibleWith: nil)
                flashButton.image = flashOffImage
                flashButton.tintColor = UIColor.lightGray
            }
        } else {
            navigationItem.setLeftBarButton(closeBarButton, animated: false)
        }

        if WeScanUI.showsAutoScanControl {
            navigationItem.setRightBarButton(autoScanButton, animated: false)
        } else {
            navigationItem.setRightBarButton(nil, animated: false)
        }
    }
    
    private func setupConstraints() {
        var quadViewConstraints = [NSLayoutConstraint]()
        var shutterButtonConstraints = [NSLayoutConstraint]()
        var surfaceHintConstraints = [NSLayoutConstraint]()
        var activityIndicatorConstraints = [NSLayoutConstraint]()
        var instructionLabelConstraints = [NSLayoutConstraint]()
        var hintPillConstraints = [NSLayoutConstraint]()
        
        instructionLabelConstraints = [
            instructionLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            instructionLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24.0),
            instructionLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24.0)
        ]

        surfaceHintConstraints = [
            surfaceHintLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            surfaceHintLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24.0),
            surfaceHintLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24.0),
            surfaceHintLabel.bottomAnchor.constraint(equalTo: shutterButton.topAnchor, constant: -14.0)
        ]

        hintPillConstraints = [
            hintPillView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hintPillView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            hintPillView.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 36.0),
            hintPillView.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -36.0)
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
            instructionLabelConstraints.append(instructionLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16.0))
            
            let shutterButtonBottomConstraint = view.safeAreaLayoutGuide.bottomAnchor.constraint(equalTo: shutterButton.bottomAnchor, constant: 12.0)
            shutterButtonConstraints.append(shutterButtonBottomConstraint)
        } else {
            instructionLabelConstraints.append(instructionLabel.topAnchor.constraint(equalTo: topLayoutGuide.bottomAnchor, constant: 16.0))
            
            let shutterButtonBottomConstraint = view.bottomAnchor.constraint(equalTo: shutterButton.bottomAnchor, constant: 12.0)
            shutterButtonConstraints.append(shutterButtonBottomConstraint)
        }
        
        NSLayoutConstraint.activate(quadViewConstraints + shutterButtonConstraints + surfaceHintConstraints + activityIndicatorConstraints + instructionLabelConstraints + hintPillConstraints)
    }

    private func styledInstruction(_ text: String) -> NSAttributedString {
        let base = NSMutableAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: 16, weight: .regular),
            .foregroundColor: UIColor.white
        ])
        let keywords = ["fronte", "retro", "pagina dati", "codice fiscale"]
        let nsText = text as NSString
        for keyword in keywords {
            let range = nsText.range(of: keyword, options: .caseInsensitive)
            if range.location != NSNotFound {
                base.addAttributes([
                    .font: UIFont.systemFont(ofSize: 16, weight: .bold),
                    .foregroundColor: ScannerViewController.brandAccent
                ], range: range)
            }
        }
        return base
    }

    private func scheduleDarkSurfaceHint() {
        guard hintWorkItem == nil, hintPillView.isHidden else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !CaptureSession.current.isEditing else { return }
            self.hintPillLabel.text = "Posiziona il documento\nsu uno sfondo più scuro"
            self.hintPillView.isHidden = false
            self.hintWorkItem = nil
        }
        hintWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func hideHintPill() {
        hintWorkItem?.cancel()
        hintWorkItem = nil
        hintPillView.isHidden = true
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
        hideHintPill()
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
            scheduleDarkSurfaceHint()
            return
        }
        hideHintPill()
        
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
