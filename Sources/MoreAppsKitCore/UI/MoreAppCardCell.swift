//
//  MoreAppCardCell.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 8/1/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
import UIKit

// Tests subclass the cell to supply tvOS focus and motion state without an active scene.
@MainActor
class MoreAppCardCell: UICollectionViewCell {
  static let reuseIdentifier = "MoreAppCardCell"

  private static let cardBackgroundColor: UIColor = {
    #if os(tvOS)
      return UIColor { traits in
        traits.userInterfaceStyle == .light
          ? UIColor(white: 0.92, alpha: 1)
          : UIColor(white: 0.16, alpha: 1)
      }
    #else
      return .secondarySystemBackground
    #endif
  }()

  private static let focusedBackgroundColor: UIColor = {
    #if os(tvOS)
      return UIColor { traits in
        traits.userInterfaceStyle == .light
          ? .white
          : UIColor(white: 0.27, alpha: 1)
      }
    #else
      return .tertiarySystemBackground
    #endif
  }()

  private static let iconBackgroundColor: UIColor = {
    #if os(tvOS)
      return UIColor { traits in
        traits.userInterfaceStyle == .light
          ? UIColor(white: 0.84, alpha: 1)
          : UIColor(white: 0.24, alpha: 1)
      }
    #else
      return .tertiarySystemBackground
    #endif
  }()

  private let iconImageView = UIImageView()
  private let nameLabel = UILabel()
  private let subtitleLabel = UILabel()
  private let textStack = UIStackView()
  private let contentStack = UIStackView()
  private let initialLabel = UILabel()
  private let actionLabel = UILabel()
  private lazy var stackedWidth = textStack.widthAnchor.constraint(equalTo: contentStack.widthAnchor)
  #if os(tvOS)
    private var spacing: CGFloat = 0
    private var edgeInset: CGFloat = 0
    private var shadowGeometry: (bounds: CGRect, radius: CGFloat)?
  #endif
  private var imageTask: Task<Void, Never>?
  private(set) var representedAppID: MoreApp.ID?

  override init(frame: CGRect) {
    super.init(frame: frame)
    setUpViews()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("MoreAppCardCell supports programmatic initialization only.")
  }

  deinit {
    imageTask?.cancel()
  }

  override func prepareForReuse() {
    super.prepareForReuse()
    imageTask?.cancel()
    imageTask = nil
    representedAppID = nil
    iconImageView.image = nil
    initialLabel.text = nil
    actionLabel.text = nil
    #if os(tvOS)
      applyFocus(false)
    #endif
    nameLabel.text = nil
    subtitleLabel.text = nil
    contentView.alpha = 1
    contentView.transform = .identity
    transform = .identity
    layer.zPosition = 0
  }

  override var isHighlighted: Bool {
    didSet {
      #if os(iOS)
        UIView.animate(
          withDuration: 0.16,
          delay: 0,
          options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
          self.contentView.alpha = self.isHighlighted ? 0.68 : 1
          self.contentView.transform =
            self.isHighlighted
            ? CGAffineTransform(scaleX: 0.985, y: 0.985)
            : .identity
        }
      #endif
    }
  }

  #if os(tvOS)
    override var canBecomeFocused: Bool { true }
    var reduceMotionEnabled: Bool { UIAccessibility.isReduceMotionEnabled }

    @objc private func reduceMotionDidChange(_ notification: Notification) {
      guard isFocused else { return }
      applyFocus(true)
    }

    override func didUpdateFocus(
      in context: UIFocusUpdateContext,
      with coordinator: UIFocusAnimationCoordinator
    ) {
      super.didUpdateFocus(in: context, with: coordinator)

      let isFocused = context.nextFocusedView === self
      coordinator.addCoordinatedAnimations {
        self.applyFocus(isFocused)
      }
    }

    func applyFocus(_ focused: Bool, reduceMotion: Bool? = nil) {
      updateFocusScale(focused, reduceMotion: reduceMotion)
      layer.zPosition = focused ? 1 : 0
      layer.shadowOpacity = focused ? 0.42 : 0
      contentView.layer.borderWidth = focused ? 4 : 0
      contentView.backgroundColor = focused ? Self.focusedBackgroundColor : Self.cardBackgroundColor
    }

    private func updateFocusScale(_ focused: Bool, reduceMotion: Bool? = nil) {
      let scale =
        focused
        ? MoreAppsCardMetrics.focusScale(
          width: bounds.width, spacing: spacing, edgeInset: edgeInset,
          reduceMotion: reduceMotion ?? reduceMotionEnabled
        ) : 1
      let target = CGAffineTransform(scaleX: scale, y: scale)
      if transform != target { transform = target }
    }
  #endif

  func configure(
    with app: MoreApp,
    configuration: MoreAppsConfiguration,
    imageLoader: any MoreAppsImageLoading,
    catalog: Bool = false
  ) {
    representedAppID = app.id
    imageTask?.cancel()

    contentView.layer.cornerRadius = configuration.cardCornerRadius
    setNeedsLayout()
    #if os(tvOS)
      spacing = configuration.cardSpacing
      edgeInset = min(configuration.contentInsets.leading, configuration.contentInsets.trailing)
      applyFocus(isFocused)
    #endif
    updateLayout()
    nameLabel.text = app.name
    subtitleLabel.text = app.subtitle
    subtitleLabel.isHidden =
      !configuration.showsSubtitle
      || app.subtitle?.isEmpty != false
    if catalog {
      textStack.setCustomSpacing(
        subtitleLabel.isHidden ? MoreAppsCardMetrics.subtitleToActionSpacing : MoreAppsCardMetrics.textSpacing,
        after: nameLabel)
    }

    let placeholder =
      UIImage(
        systemName: configuration.placeholderSystemImageName
      ) ?? UIImage(systemName: "app")
    initialLabel.text = app.name.first(where: { !$0.isWhitespace })
      .flatMap { String($0).localizedUppercase.first }
      .map(String.init)
    initialLabel.isHidden = true
    iconImageView.image = placeholder
    iconImageView.tintColor = .secondaryLabel

    let caption = Self.caption(for: app, configuration: configuration)
    accessibilityTraits = caption.available ? [.button] : [.button, .notEnabled]
    actionLabel.textColor = caption.available ? .link : .secondaryLabel
    actionLabel.text = caption.action
    accessibilityLabel = [app.name, subtitleLabel.isHidden ? nil : app.subtitle, caption.action]
      .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    accessibilityHint = caption.hint
    loadIcon(app, imageLoader: imageLoader)
  }

  static func caption(for app: MoreApp, configuration: MoreAppsConfiguration)
    -> (action: String, hint: String?, available: Bool)
  {
    let destination = app.destination(for: .current)
    let canOpen =
      MoreAppsURLPolicy.allowedDeepLink(
        destination?.deepLinkURL, allowedCustomSchemes: configuration.allowedCustomDeepLinkSchemes
      ) != nil
    let hasStore = destination.flatMap { MoreAppsURLPolicy.allowedAppStoreURL($0.appStoreURL) } != nil
    let actionKey: String.LocalizationValue
    let hintKey: String.LocalizationValue?
    let available = canOpen || hasStore
    if !canOpen {
      actionKey = hasStore ? "more_apps_store_action" : "more_apps_unavailable"
      hintKey = hasStore ? "more_apps_store_hint" : nil
    } else if !hasStore {
      actionKey = "more_apps_open_action"
      hintKey = "more_apps_app_only_hint"
    } else {
      #if os(iOS)
        let presentsOptions =
          configuration.selectionBehavior == .platformPresentation
        actionKey =
          presentsOptions
          ? "more_apps_open_or_view_action"
          : "more_apps_open_action"
        hintKey =
          presentsOptions
          ? "more_apps_open_or_view_hint"
          : "more_apps_open_hint"
      #else
        actionKey = "more_apps_open_action"
        hintKey = "more_apps_open_hint"
      #endif
    }
    let action = String(localized: actionKey, bundle: .module)
    return (action, hintKey.map { String(localized: $0, bundle: .module) }, available)
  }

  private func loadIcon(_ app: MoreApp, imageLoader: any MoreAppsImageLoading) {
    guard let iconURL = app.iconURL else {
      showInitial()
      return
    }

    let appID = app.id
    imageTask = Task { [weak self] in
      do {
        let image = try await imageLoader.image(for: iconURL)
        try Task.checkCancellation()
        guard let self, self.representedAppID == appID else {
          return
        }
        self.iconImageView.image = image
        self.iconImageView.tintColor = nil
      } catch is CancellationError {
        // Cache invalidation cancels the loader without cancelling this task.
        return
      } catch let error as URLError where error.code == .cancelled {
        // Injected loaders may forward URLSession cancellation directly.
        return
      } catch {
        guard !Task.isCancelled, let self, self.representedAppID == appID else { return }
        self.showInitial()
      }
    }
  }

  private func showInitial() {
    guard initialLabel.text != nil else { return }
    iconImageView.image = nil
    initialLabel.isHidden = false
  }

  override func layoutSubviews() {
    updateLayout()
    super.layoutSubviews()
    #if os(tvOS)
      if isFocused { updateFocusScale(true) }
      let radius = contentView.layer.cornerRadius
      if shadowGeometry?.bounds != bounds || shadowGeometry?.radius != radius {
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: radius).cgPath
        shadowGeometry = (bounds, radius)
      }
    #endif
  }

  private func updateLayout() {
    let stacked = MoreAppsCardMetrics.stacksContent(width: bounds.width, traits: traitCollection)
    guard stackedWidth.isActive != stacked else { return }
    stackedWidth.isActive = false
    contentStack.axis = stacked ? .vertical : .horizontal
    contentStack.alignment = stacked ? .leading : .center
    stackedWidth.isActive = stacked
    nameLabel.numberOfLines = stacked ? 4 : 2
    subtitleLabel.numberOfLines = stacked ? 3 : 2
  }

  private func setUpViews() {
    registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (cell: MoreAppCardCell, _) in
      cell.updateLayout()
    }
    isAccessibilityElement = true
    accessibilityTraits = [.button]

    contentView.backgroundColor = Self.cardBackgroundColor
    contentView.layer.cornerCurve = .continuous
    contentView.layer.masksToBounds = true
    let inset = MoreAppsCardMetrics.contentInset
    contentView.directionalLayoutMargins = .init(top: inset, leading: inset, bottom: inset, trailing: inset)

    iconImageView.translatesAutoresizingMaskIntoConstraints = false
    iconImageView.contentMode = .scaleAspectFill
    iconImageView.clipsToBounds = true
    iconImageView.backgroundColor = Self.iconBackgroundColor

    initialLabel.translatesAutoresizingMaskIntoConstraints = false
    initialLabel.font = .preferredFont(forTextStyle: .title1)
    initialLabel.adjustsFontForContentSizeCategory = true
    initialLabel.adjustsFontSizeToFitWidth = true
    initialLabel.minimumScaleFactor = 0.2
    initialLabel.textAlignment = .center
    initialLabel.textColor = .secondaryLabel
    iconImageView.addSubview(initialLabel)

    actionLabel.font = .preferredFont(forTextStyle: .footnote)
    actionLabel.adjustsFontForContentSizeCategory = true
    actionLabel.numberOfLines = 0
    actionLabel.lineBreakMode = .byWordWrapping

    nameLabel.font = .preferredFont(forTextStyle: .headline)
    nameLabel.adjustsFontForContentSizeCategory = true
    nameLabel.textColor = .label
    nameLabel.numberOfLines = 2
    nameLabel.lineBreakMode = .byTruncatingTail

    subtitleLabel.font = .preferredFont(forTextStyle: .subheadline)
    subtitleLabel.adjustsFontForContentSizeCategory = true
    subtitleLabel.textColor = .secondaryLabel
    subtitleLabel.numberOfLines = 2
    subtitleLabel.lineBreakMode = .byTruncatingTail

    textStack.axis = .vertical
    textStack.alignment = .fill
    textStack.spacing = MoreAppsCardMetrics.textSpacing
    textStack.addArrangedSubview(nameLabel)
    textStack.addArrangedSubview(subtitleLabel)

    textStack.setCustomSpacing(MoreAppsCardMetrics.subtitleToActionSpacing, after: subtitleLabel)
    textStack.addArrangedSubview(actionLabel)

    contentStack.translatesAutoresizingMaskIntoConstraints = false
    contentStack.axis = .horizontal
    contentStack.alignment = .center
    contentStack.spacing = MoreAppsCardMetrics.iconSpacing
    contentStack.addArrangedSubview(iconImageView)
    contentStack.addArrangedSubview(textStack)
    contentView.addSubview(contentStack)

    #if os(tvOS)
      NotificationCenter.default.addObserver(
        self, selector: #selector(reduceMotionDidChange(_:)),
        name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil
      )
      layer.shadowRadius = MoreAppsCardMetrics.shadowRadius
      layer.shadowOffset = CGSize(width: 0, height: MoreAppsCardMetrics.shadowOffset)
      contentView.layer.borderColor = UIColor.systemBlue.resolvedColor(with: traitCollection).cgColor
      registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) {
        (cell: MoreAppCardCell, _) in
        cell.contentView.layer.borderColor = UIColor.systemBlue.resolvedColor(with: cell.traitCollection).cgColor
      }
      iconImageView.layer.cornerRadius = 22
    #else
      iconImageView.layer.cornerRadius = 14
    #endif

    let iconWidth = iconImageView.widthAnchor.constraint(equalToConstant: MoreAppsCardMetrics.iconSize)
    iconWidth.priority = UILayoutPriority(999)
    NSLayoutConstraint.activate([
      initialLabel.centerXAnchor.constraint(equalTo: iconImageView.centerXAnchor),
      initialLabel.centerYAnchor.constraint(equalTo: iconImageView.centerYAnchor),
      initialLabel.widthAnchor.constraint(equalTo: iconImageView.widthAnchor, multiplier: 0.75),
      initialLabel.heightAnchor.constraint(equalTo: initialLabel.widthAnchor),
      contentStack.leadingAnchor.constraint(
        equalTo: contentView.layoutMarginsGuide.leadingAnchor
      ),
      contentStack.trailingAnchor.constraint(
        equalTo: contentView.layoutMarginsGuide.trailingAnchor
      ),
      contentStack.topAnchor.constraint(
        greaterThanOrEqualTo: contentView.layoutMarginsGuide.topAnchor
      ),
      contentStack.bottomAnchor.constraint(
        lessThanOrEqualTo: contentView.layoutMarginsGuide.bottomAnchor
      ),
      contentStack.centerYAnchor.constraint(
        equalTo: contentView.layoutMarginsGuide.centerYAnchor
      ),
      iconWidth,
      iconImageView.widthAnchor.constraint(lessThanOrEqualTo: contentStack.widthAnchor),
      iconImageView.heightAnchor.constraint(equalTo: iconImageView.widthAnchor),
    ])
  }
}
#endif
