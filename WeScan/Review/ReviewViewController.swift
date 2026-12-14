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
        imageView.layer.cornerRadius = 12.0
        imageView.isOpaque = false
        imageView.image = results.croppedScan.image
        imageView.backgroundColor = .clear
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        return imageView
    }()

    private lazy var subtitleLabel: UILabel = {
        let label = UILabel()
        label.text = "Verifica che i dati del documento siano nitidi e leggibili"
        label.textColor = UIColor.white.withAlphaComponent(0.8)
        label.font = UIFont.systemFont(ofSize: 14, weight: .regular)
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private lazy var editCropPillButton: UIButton = {
        let button = UIButton(type: .system)
        button.setTitle(WeScanUI.editCropLabel, for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        button.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        button.layer.cornerRadius = 18.0
        button.contentEdgeInsets = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(editCrop), for: .touchUpInside)
        return button
    }()

    private lazy var rotatePillButton: UIButton = {
        let button = UIButton(type: .system)
        let image = UIImage(systemName: "rotate.right", named: "rotate", in: Bundle(for: ScannerViewController.self), compatibleWith: nil)
        button.setImage(image, for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        button.layer.cornerRadius = 18.0
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(rotateImage), for: .touchUpInside)
        return button
    }()

    private lazy var secondaryActionsStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [editCropPillButton])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 12.0
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private lazy var retakeButton: UIButton = {
        let button = UIButton(type: .system)
        button.setTitle("Rifai", for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        button.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        button.layer.cornerRadius = 12.0
        button.layer.borderWidth = 1.0
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.3).cgColor
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(retakeScan), for: .touchUpInside)
        return button
    }()

    private lazy var confirmButton: UIButton = {
        let button = UIButton(type: .system)
        let title = WeScanUI.confirmButtonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        button.setTitle(title.isEmpty ? "Conferma" : title, for: .normal)
        button.setTitleColor(UIColor(white: 0.07, alpha: 1.0), for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        button.backgroundColor = UIColor(red: 1.0, green: 0.757, blue: 0.027, alpha: 1.0)
        button.layer.cornerRadius = 12.0
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(finishScan), for: .touchUpInside)
        return button
    }()

    private lazy var bottomActionsStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [retakeButton, confirmButton])
        stack.axis = .horizontal
        stack.alignment = .fill
        stack.distribution = .fill
        stack.spacing = 12.0
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private lazy var enhanceButton: UIBarButtonItem = {
        let image = UIImage(systemName: "wand.and.rays.inverse", named: "enhance", in: Bundle(for: ScannerViewController.self), compatibleWith: nil)
        let button = UIBarButtonItem(image: image, style: .plain, target: self, action: #selector(toggleEnhancedImage))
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

        view.backgroundColor = .black
        enhancedImageIsAvailable = results.enhancedScan != nil
        
        setupViews()
        setupToolbar()
        setupConstraints()
        
        title = WeScanUI.reviewTitle.isEmpty ? nil : WeScanUI.reviewTitle
        navigationItem.backBarButtonItem = UIBarButtonItem(title: "", style: .plain, target: nil, action: nil)
        navigationItem.rightBarButtonItem = nil
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(true, animated: false)
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setToolbarHidden(true, animated: false)
    }
    
    // MARK: Setups
    
    private func setupViews() {
        view.addSubview(subtitleLabel)
        view.addSubview(imageView)
        view.addSubview(secondaryActionsStack)
        view.addSubview(bottomActionsStack)
    }
    
    private func setupToolbar() {
        if WeScanUI.showsRotateControl {
            if !secondaryActionsStack.arrangedSubviews.contains(rotatePillButton) {
                secondaryActionsStack.addArrangedSubview(rotatePillButton)
            }
        } else {
            secondaryActionsStack.removeArrangedSubview(rotatePillButton)
            rotatePillButton.removeFromSuperview()
        }
    }
    
    private func setupConstraints() {
        var constraints: [NSLayoutConstraint] = [
            subtitleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24.0),
            subtitleLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24.0),

            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16.0),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16.0),
            imageView.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 16.0),
            imageView.bottomAnchor.constraint(equalTo: secondaryActionsStack.topAnchor, constant: -16.0),

            secondaryActionsStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            secondaryActionsStack.bottomAnchor.constraint(equalTo: bottomActionsStack.topAnchor, constant: -20.0),
            editCropPillButton.heightAnchor.constraint(equalToConstant: 36.0),
            rotatePillButton.widthAnchor.constraint(equalToConstant: 36.0),
            rotatePillButton.heightAnchor.constraint(equalToConstant: 36.0),

            bottomActionsStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16.0),
            bottomActionsStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16.0),
            bottomActionsStack.heightAnchor.constraint(equalToConstant: 50.0),
            confirmButton.widthAnchor.constraint(equalTo: retakeButton.widthAnchor, multiplier: 1.35)
        ]

        if #available(iOS 11.0, *) {
            constraints.append(subtitleLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16.0))
            constraints.append(bottomActionsStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16.0))
        } else {
            constraints.append(subtitleLabel.topAnchor.constraint(equalTo: topLayoutGuide.bottomAnchor, constant: 16.0))
            constraints.append(bottomActionsStack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16.0))
        }

        NSLayoutConstraint.activate(constraints)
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
    
    @objc private func retakeScan() {
        navigationController?.popViewController(animated: true)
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
