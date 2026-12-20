//
//  MoreAppsScreenStatus.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import UIKit

  @MainActor
  final class MoreAppsScreenStatus: UIView {
    let retry = UIButton(configuration: .filled())
    private let skeleton = CatalogSkeleton()
    private let stack = UIStackView()
    private var mode: Mode?

    enum Mode { case loading, empty, error, cached, refreshing, hidden }
    private let message = UILabel()

    init() {
      super.init(frame: .zero)
      message.font = .preferredFont(forTextStyle: .body)
      message.adjustsFontForContentSizeCategory = true
      message.numberOfLines = 0
      message.textAlignment = .center
      #if os(tvOS)
        message.textColor = .white
      #endif
      addSubview(skeleton)
      stack.addArrangedSubview(message)
      stack.addArrangedSubview(retry)
      stack.axis = .vertical
      stack.alignment = .center
      stack.spacing = 12
      addSubview(stack)
      stack.translatesAutoresizingMaskIntoConstraints = false
      NSLayoutConstraint.activate([
        stack.centerXAnchor.constraint(equalTo: centerXAnchor),
        stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -32),
      ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
      super.layoutSubviews()
      skeleton.frame = bounds
    }

    func noticeHeight(width: CGFloat) -> CGFloat {
      let size = stack.systemLayoutSizeFitting(
        CGSize(width: max(1, width - 32), height: 0),
        withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
      return ceil(size.height) + 24
    }

    func update(_ next: Mode) {
      guard next != mode else { return }
      mode = next
      isHidden = next == .hidden
      skeleton.isHidden = next != .loading
      stack.isHidden = next == .loading
      retry.isHidden = next != .cached && next != .error
      retry.setTitle(
        next == .cached
          ? String(localized: "more_apps_refresh", bundle: .module)
          : String(localized: "more_apps_retry", bundle: .module), for: .normal)
      switch next {
      case .loading, .refreshing: message.text = String(localized: "more_apps_loading", bundle: .module)
      case .cached: message.text = String(localized: "more_apps_cached", bundle: .module)
      case .empty: message.text = String(localized: "more_apps_empty", bundle: .module)
      case .error: message.text = String(localized: "more_apps_error", bundle: .module)
      case .hidden: break
      }
    }
  }

  /// Static placeholders preserve the horizontal rhythm without continuous motion.
  @MainActor
  private final class CatalogSkeleton: UIView {
    override init(frame: CGRect) {
      super.init(frame: frame)
      backgroundColor = .clear
      isAccessibilityElement = true
      accessibilityLabel = String(localized: "more_apps_loading", bundle: .module)
      contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
      #if os(tvOS)
        UIColor.white.withAlphaComponent(0.12).setFill()
        let width: CGFloat = 600
        let height: CGFloat = 190
      #else
        UIColor.secondarySystemFill.setFill()
        let width = min(340, max(1, bounds.width - 56))
        let height: CGFloat = 112
      #endif
      func block(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        let left = effectiveUserInterfaceLayoutDirection == .rightToLeft ? bounds.width - x - w : x
        UIBezierPath(roundedRect: CGRect(x: left, y: y, width: w, height: h), cornerRadius: min(16, h / 3)).fill()
      }
      block(16, 20, bounds.width * 0.45, 32)
      for y in stride(from: CGFloat(88), to: bounds.height, by: height + 84) {
        block(16, y, min(160, bounds.width * 0.3), 20)
        for x in stride(from: CGFloat(16), to: bounds.width, by: width + 12) {
          block(x, y + 36, width, height)
        }
      }
    }
  }
#endif
