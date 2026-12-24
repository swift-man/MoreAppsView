//
//  MoreAppsTitleLabel.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/12/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import UIKit

  @MainActor
  final class MoreAppsTitleLabel: UILabel {
    var showsBackdrop = false {
      didSet {
        #if os(tvOS)
          backdrop.isHidden = !showsBackdrop || isHidden
        #endif
      }
    }

    #if os(tvOS)
      static let backdropVerticalPadding: CGFloat = 6
      private let backdrop = Backdrop()

      // tvOS titles only appear over the full screen's dark gradient or artwork.
      override init(frame: CGRect) {
        super.init(frame: frame)
        textColor = .white
      }

      @available(*, unavailable)
      required init?(coder: NSCoder) { fatalError() }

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
        let padding = [
          backdrop.leftAnchor.constraint(equalTo: leftAnchor, constant: -16),
          backdrop.rightAnchor.constraint(equalTo: rightAnchor, constant: 16),
          backdrop.topAnchor.constraint(equalTo: topAnchor, constant: -Self.backdropVerticalPadding),
          backdrop.bottomAnchor.constraint(equalTo: bottomAnchor, constant: Self.backdropVerticalPadding),
        ]
        padding.forEach { $0.priority = .defaultLow }
        NSLayoutConstraint.activate(
          padding + [
            backdrop.leftAnchor.constraint(greaterThanOrEqualTo: superview.leftAnchor),
            backdrop.rightAnchor.constraint(lessThanOrEqualTo: superview.rightAnchor),
            backdrop.topAnchor.constraint(greaterThanOrEqualTo: superview.topAnchor),
            backdrop.bottomAnchor.constraint(lessThanOrEqualTo: superview.bottomAnchor),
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
#endif
