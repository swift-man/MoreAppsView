//
//  MoreAppsScreenStatus.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import UIKit

@MainActor
final class MoreAppsScreenStatus: UIView {
  let retry = UIButton(configuration: .filled())
  private let spinner = UIActivityIndicatorView(style: .large)
  private let message = UILabel()

  init() {
    super.init(frame: .zero)
    message.font = .preferredFont(forTextStyle: .body)
    message.adjustsFontForContentSizeCategory = true
    message.numberOfLines = 3
    message.textAlignment = .center
    #if os(tvOS)
      message.textColor = .white
      spinner.color = .white
    #endif
    retry.setTitle(String(localized: "more_apps_retry", bundle: .module), for: .normal)
    let stack = UIStackView(arrangedSubviews: [spinner, message, retry])
    stack.axis = .vertical
    stack.alignment = .center
    stack.spacing = 24
    addSubview(stack)
    stack.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: centerYAnchor),
      stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  func update(loading: Bool, empty: Bool) {
    if loading { spinner.startAnimating() } else { spinner.stopAnimating() }
    retry.isHidden = loading
    message.text =
      loading
      ? String(localized: "more_apps_loading", bundle: .module)
      : empty
        ? String(localized: "more_apps_empty", bundle: .module)
        : String(localized: "more_apps_error", bundle: .module)
  }
}
