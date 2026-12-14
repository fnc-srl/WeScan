//
//  ReviewViewController.swift
//  WeScan
//
//  Created by Boris Emorine on 2/25/18.
//  Copyright © 2018 WeTransfer. All rights reserved.
//

import UIKit

/// The `ReviewViewController` offers an interface to review the image after it has been cropped and deskwed according to the passed in quadrilateral.
final class ReviewViewController: UIViewController {
    
    private var rotationAngle = Measurement<UnitAngle>(value: 0, unit: .degrees)
    private var enhancedImageIsAvailable = false
    private var isCurrentlyDisplayingEnhancedImage = false
    
    lazy var imageView: UIImageView = {
        let imageView = UIImageView()
        imageView.clipsToBounds = true
        imageView.isOpaque = true
        imageView.image = results.croppedScan.image
        imageView.backgroundColor = .black
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        return imageView
    }()
    
    private lazy var enhanceButton: UIBarButtonItem = {
        let image = UIImage(systemName: "wand.and.rays.inverse", named: "enhance", in: Bundle(for: ScannerViewController.self), compatibleWith: nil)
        let button = UIBarButtonItem(image: image, style: .plain, target: self, action: #selector(toggleEnhancedImage))
        button.tintColor = .white
        return button
    }()
    
    private lazy var rotateButton: UIBarButtonItem = {
        let image = UIImage(systemName: "rotate.right", named: "rotate", in: Bundle(for: ScannerViewController.self), compatibleWith: nil)
        let button = UIBarButtonItem(image: image, style: .plain, target: self, action: #selector(rotateImage))
        button.tintColor = .white
        return button
    }()

    /// #1 (fnc): reopens the corner editor on the original capture. Always available,
    /// so the direct capture -> review path can still be corrected when the detection
    /// was imprecise.
    private lazy var editCropButton: UIBarButtonItem = {
        let button = UIBarButtonItem(title: WeScanUI.editCropLabel, style: .plain, target: self, action: #selector(editCrop))
        button.tintColor = .white
        return button
    }()
    
    private lazy var doneButton: UIBarButtonItem = {
        let title = WeScanUI.confirmButtonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let button: UIBarButtonItem
        if title.isEmpty {
            button = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(finishScan))
        } else {
            button = UIBarButtonItem(title: title, style: .done, target: self, action: #selector(finishScan))
        }
        button.tintColor = .white
        return button
    }()
    
    /// Results currently displayed. #1 (fnc): replaced by the corner editor when the
    /// user adjusts the crop from this screen.
    private var results: ImageScannerResults
    
    // MARK: - Life Cycle
    
    init(results: ImageScannerResults) {
        self.results = results
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()

        enhancedImageIsAvailable = results.enhancedScan != nil
        
        setupViews()
        setupToolbar()
        setupConstraints()
        
        title = WeScanUI.reviewTitle.isEmpty ? nil : WeScanUI.reviewTitle
        navigationItem.backBarButtonItem = UIBarButtonItem(title: "", style: .plain, target: nil, action: nil)
        navigationItem.rightBarButtonItem = doneButton
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        
        // #1 (fnc): the toolbar holds «Modifica ritaglio» (and, when available, the
        // enhance/rotate actions), so it is always shown on the review screen.
        navigationController?.setToolbarHidden(false, animated: true)
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setToolbarHidden(true, animated: true)
    }
    
    // MARK: Setups
    
    private func setupViews() {
        view.addSubview(imageView)
    }
    
    private func setupToolbar() {
        navigationController?.toolbar.barStyle = .blackTranslucent

        var items: [UIBarButtonItem] = [
            UIBarButtonItem(barButtonSystemItem: .fixedSpace, target: nil, action: nil),
            editCropButton,
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        ]

        // Keep the original colour scan: the monochrome enhancement is not offered.
        // The rotate-photo action is caller-configurable: `WeScanUI.showsRotateControl`
        // `false` leaves the toolbar without it, and `finishScan` then applies no
        // rotation at all (the angle stays 0), so the delivered crop/orientation and
        // the OCR input are exactly the captured ones.
        if WeScanUI.showsRotateControl {
            items.append(rotateButton)
            items.append(UIBarButtonItem(barButtonSystemItem: .fixedSpace, target: nil, action: nil))
        }

        toolbarItems = items
    }
    
    private func setupConstraints() {
        imageView.translatesAutoresizingMaskIntoConstraints = false
        
        var imageViewConstraints: [NSLayoutConstraint] = []
        if #available(iOS 11.0, *) {
            imageViewConstraints = [
                view.safeAreaLayoutGuide.topAnchor.constraint(equalTo: imageView.safeAreaLayoutGuide.topAnchor),
                view.safeAreaLayoutGuide.trailingAnchor.constraint(equalTo: imageView.safeAreaLayoutGuide.trailingAnchor),
                view.safeAreaLayoutGuide.bottomAnchor.constraint(equalTo: imageView.safeAreaLayoutGuide.bottomAnchor),
                view.safeAreaLayoutGuide.leadingAnchor.constraint(equalTo: imageView.safeAreaLayoutGuide.leadingAnchor)
            ]
        } else {
            imageViewConstraints = [
                view.topAnchor.constraint(equalTo: imageView.topAnchor),
                view.trailingAnchor.constraint(equalTo: imageView.trailingAnchor),
                view.bottomAnchor.constraint(equalTo: imageView.bottomAnchor),
                view.leadingAnchor.constraint(equalTo: imageView.leadingAnchor)
            ]
        }
        
        NSLayoutConstraint.activate(imageViewConstraints)
    }
    
    // MARK: - Actions
    
    @objc private func reloadImage() {
        if enhancedImageIsAvailable, isCurrentlyDisplayingEnhancedImage {
            imageView.image = results.enhancedScan?.image.rotated(by: rotationAngle) ?? results.enhancedScan?.image
        } else {
            imageView.image = results.croppedScan.image.rotated(by: rotationAngle) ?? results.croppedScan.image
        }
    }
    
    @objc func toggleEnhancedImage() {
        guard enhancedImageIsAvailable else { return }
        
        isCurrentlyDisplayingEnhancedImage.toggle()
        reloadImage()
      
        if isCurrentlyDisplayingEnhancedImage {
            enhanceButton.tintColor = .yellow
        } else {
            enhanceButton.tintColor = .white
        }
    }
    
    @objc func rotateImage() {
        rotationAngle.value += 90
        
        if rotationAngle.value == 360 {
            rotationAngle.value = 0
        }
        
        reloadImage()
    }

    /// #1 (fnc): opens the corner editor on the original capture. Confirming there
    /// returns to this review with the corrected crop; going back leaves the
    /// displayed results untouched.
    @objc private func editCrop() {
        guard let navigationController = navigationController else { return }

        let editViewController = EditScanViewController(image: results.originalScan.image,
                                                       quad: results.detectedRectangle,
                                                       rotateImage: false) { [weak self] newResults in
            guard let self = self else { return }

            self.results = newResults
            self.enhancedImageIsAvailable = newResults.enhancedScan != nil
            if !self.enhancedImageIsAvailable {
                self.isCurrentlyDisplayingEnhancedImage = false
            }
            self.setupToolbar()
            self.reloadImage()
            self.navigationController?.popViewController(animated: true)
        }

        navigationController.pushViewController(editViewController, animated: true)
    }
    
    @objc private func finishScan() {
        guard let imageScannerController = navigationController as? ImageScannerController else { return }
        
        var newResults = results
        newResults.croppedScan.rotate(by: rotationAngle)
        newResults.enhancedScan?.rotate(by: rotationAngle)
        newResults.doesUserPreferEnhancedScan = isCurrentlyDisplayingEnhancedImage
        imageScannerController.imageScannerDelegate?.imageScannerController(imageScannerController, didFinishScanningWithResults: newResults)
    }

}
