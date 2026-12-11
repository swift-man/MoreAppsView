//
//  MoreAppsTitleLabel.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/12/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import UIKit

@MainActor
final class MoreAppsTitleLabel: UILabel {
  var showsBackdrop = false {
    didSet {
      #if os(tvOS)
        textColor = showsBackdrop ? .white : .label
        backdrop.isHidden = !showsBackdrop || isHidden
        if oldValue && !showsBackdrop { backdropDidHide?() }
      #endif
    }
  }

  #if os(tvOS)
    private let backdrop = Backdrop()
    var backdropDidHide: (() -> Void)?

    override var isHidden: Bool {
      didSet { backdrop.isHidden = !showsBackdrop || isHidden }
    }

    override func didMoveToSuperview() {
      super.didMoveToSuperview()
      backdrop.removeFromSuperview()
      guard let superview else { return }
      backdrop.isHidden = !showsBackdrop || isHidden
      backdrop.translatesAutoresizingMaskIntoConstraints = false
      superview.insertSubview(backdrop, belowSubview: self)
      // Let the padding collapse before compressing the title itself.
      let left = backdrop.leftAnchor.constraint(equalTo: leftAnchor, constant: -16)
      let right = backdrop.rightAnchor.constraint(equalTo: rightAnchor, constant: 16)
      left.priority = .defaultLow
      right.priority = .defaultLow
      NSLayoutConstraint.activate([
        left, right,
        backdrop.leftAnchor.constraint(greaterThanOrEqualTo: superview.leftAnchor),
        backdrop.rightAnchor.constraint(lessThanOrEqualTo: superview.rightAnchor),
        backdrop.topAnchor.constraint(equalTo: topAnchor, constant: -6),
        backdrop.bottomAnchor.constraint(equalTo: bottomAnchor, constant: 6),
      ])
    }

    private final class Backdrop: UIView {
      override class var layerClass: AnyClass { CAGradientLayer.self }

      override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        guard let gradient = layer as? CAGradientLayer else { return }
        gradient.colors = [0.76, 0.58].map { UIColor.black.withAlphaComponent($0).cgColor }
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
      }

      @available(*, unavailable)
      required init?(coder: NSCoder) { fatalError() }
    }
  #endif
}
