//
//  MoreAppsCardDesignTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/12/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import MoreAppsKit
  import MoreAppsNetworking
  import Testing
  import UIKit

  @testable import MoreAppsKitCore

  @MainActor
  struct MoreAppsCardDesignTests {
    private func labels(in view: UIView) -> [UILabel] {
      if let label = view as? UILabel { return [label] }
      return view.subviews.flatMap { labels(in: $0) }
    }

    @Test
    func storeOnlyCardShowsInitialAndSameActionForVoiceOver() throws {
      let cell = MoreAppCardCell(frame: .zero)
      cell.configure(
        with: TestFixtures.app(id: "한글", platforms: [.current]),
        configuration: .default,
        imageLoader: MoreAppsImageLoader.shared
      )
      let visible = labels(in: cell).filter { !$0.isHidden }
      let initial = try #require(visible.first { $0.text == "한" })
      #expect(visible.contains { $0.text == "App Store" })
      #expect(cell.accessibilityLabel?.contains("App Store") == true)
      cell.prepareForReuse()
      #expect(initial.text == nil)
    }

    @Test
    func voiceOverOmitsHiddenSubtitle() {
      let cell = MoreAppCardCell(frame: .zero)
      for visible in [false, true] {
        cell.configure(
          with: TestFixtures.app(platforms: [.current]), configuration: .init(showsSubtitle: visible),
          imageLoader: MoreAppsImageLoader.shared
        )
        #expect(cell.accessibilityLabel?.contains("Subtitle") == visible)
      }
      let traits = cell.traitCollection
      let shown = MoreAppsCardMetrics(traits: traits, availableWidth: 180, showsSubtitle: true)
      let hidden = MoreAppsCardMetrics(traits: traits, availableWidth: 180, showsSubtitle: false)
      let line = ceil(UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits).lineHeight)
      let extra = CGFloat(shown.subtitleLines) * line + MoreAppsCardMetrics.subtitleToActionSpacing
      #expect(shown.size.height - hidden.size.height == extra)
    }

    @Test
    func expandedUppercaseInitialUsesOneCharacter() {
      let cell = MoreAppCardCell(frame: .zero)
      let app = MoreApp(id: "sharp-s", bundleIdentifier: "example.test", name: " ßeta", destinations: [], sortOrder: 0)
      cell.configure(with: app, configuration: .default, imageLoader: MoreAppsImageLoader.shared)
      #expect(labels(in: cell).contains { !$0.isHidden && $0.text == "S" })
    }

    @Test
    func unavailableAndDeepLinkOnlyCardsDoNotAdvertiseTheStore() throws {
      let cell = MoreAppCardCell(frame: .zero)
      let app = TestFixtures.app(
        platforms: [.current], appStoreURL: try #require(URL(string: "https://example.org"))
      )
      cell.configure(with: app, configuration: .default, imageLoader: MoreAppsImageLoader.shared)
      #expect(cell.accessibilityTraits.contains(.notEnabled))
      #expect(cell.accessibilityHint == nil)
      let unavailable = String(localized: "more_apps_unavailable", bundle: .module)
      let caption = try #require(labels(in: cell).first { $0.text == unavailable })
      #expect(caption.textColor == .secondaryLabel)
      cell.configure(
        with: app,
        configuration: .init(allowedCustomDeepLinkSchemes: ["sample"], selectionBehavior: .platformPresentation),
        imageLoader: MoreAppsImageLoader.shared
      )
      #expect(!cell.accessibilityTraits.contains(.notEnabled))
      #expect(caption.textColor == .link)
      #expect(cell.accessibilityHint == String(localized: "more_apps_app_only_hint", bundle: .module))
      let action = String(localized: "more_apps_open_action", bundle: .module)
      #expect(labels(in: cell).contains { $0.text == action })
    }

    @Test
    func unavailableWidthCollapsesRowAndRestoresCurrentHeight() async throws {
      let view = MoreAppsView(configuration: .init(showsTitle: false))
      let collection = try #require(view.viewportSubviews.compactMap { $0 as? UICollectionView }.first)
      let layout = try #require(collection.collectionViewLayout as? UICollectionViewFlowLayout)
      view.frame = CGRect(x: 0, y: 0, width: 500, height: 400)
      let applied = AsyncTestSignal()
      view.snapshotDidApply = { applied.signal() }
      view.setApps([TestFixtures.app(platforms: [.current])])
      await applied.wait()
      view.layoutIfNeeded()
      let validSize = layout.itemSize
      #expect(view.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).height > 0)
      #expect(validSize.width > 200)
      #expect(!collection.isHidden)
      try #require(collection.numberOfSections == 1)
      #expect(collection.numberOfItems(inSection: 0) == 1)
      let minimumHostWidth = MoreAppsCardMetrics.minimumWidth + 32
      for width: CGFloat in [minimumHostWidth - 1, 60, 32, 16, 0] {
        view.bounds.size.width = width
        view.setNeedsLayout()
        view.layoutIfNeeded()
        #expect(layout.itemSize == validSize)
        #expect(collection.isHidden)
        #expect(view.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).height == 0)
      }
      let proposed = CGSize(width: minimumHostWidth, height: 0)
      let measured = view.systemLayoutSizeFitting(
        proposed, withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
      )
      #expect(measured.height > 0)
      #expect(view.systemLayoutSizeFitting(proposed).height == 0)
      #expect(collection.isHidden)
      #expect(layout.itemSize == validSize)
      view.bounds.size.width = minimumHostWidth
      view.setNeedsLayout()
      view.layoutIfNeeded()
      #expect(!collection.isHidden)
      #expect(layout.itemSize.width == MoreAppsCardMetrics.minimumWidth)
      let expectedHeight = layout.itemSize.height + layout.sectionInset.top + layout.sectionInset.bottom
      #expect(measured.height == expectedHeight)
      #expect(view.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).height == expectedHeight)
      #expect(collection.numberOfItems(inSection: 0) == 1)
    }

    @Test(arguments: [true, false])
    func widthConstrainedFittingRespectsHostMinimumHeight(showsTitle: Bool) {
      let view = MoreAppsView(configuration: .init(title: "A", showsTitle: showsTitle, hidesWhenEmpty: false))
      view.translatesAutoresizingMaskIntoConstraints = false
      let target = CGSize(width: 700, height: 0)
      func measure() -> CGSize {
        view.systemLayoutSizeFitting(
          target, withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        )
      }
      let natural = measure()
      let minimum = max(400, natural.height + 50)
      let constraint = view.heightAnchor.constraint(greaterThanOrEqualToConstant: minimum)
      constraint.isActive = true
      #expect(measure() == CGSize(width: target.width, height: minimum))
      constraint.isActive = false
      #expect(measure() == natural)
    }

    @Test
    func singleArgumentFittingRespectsRequiredHostWidth() {
      let view = MoreAppsView(configuration: .init(showsTitle: false, hidesWhenEmpty: false))
      view.translatesAutoresizingMaskIntoConstraints = false
      view.widthAnchor.constraint(equalToConstant: 500).isActive = true
      view.bounds.size.width = 500
      view.setNeedsLayout()
      view.layoutIfNeeded()

      let measured = view.systemLayoutSizeFitting(CGSize(width: 100, height: 0))
      #expect(measured.width == 500)
      #expect(measured.height > 0)
      #expect(measured == view.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize))
    }

    @Test
    func titleGapCollapsesAndReturnsWithCardRow() throws {
      let view = MoreAppsView(configuration: .init(title: "A", hidesWhenEmpty: false))
      let title = try #require(view.viewportSubviews.compactMap { $0 as? MoreAppsTitleLabel }.first)
      let collection = try #require(view.viewportSubviews.compactMap { $0 as? UICollectionView }.first)
      let layout = try #require(collection.collectionViewLayout as? UICollectionViewFlowLayout)
      let minimum = MoreAppsCardMetrics.minimumWidth + 32
      for width in [minimum, minimum - 1, minimum] {
        view.bounds.size.width = width
        view.setNeedsLayout()
        view.layoutIfNeeded()
        let height = view.systemLayoutSizeFitting(
          CGSize(width: width, height: 0),
          withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        let row = layout.itemSize.height + layout.sectionInset.top + layout.sectionInset.bottom
        let expected = title.intrinsicContentSize.height + (width < minimum ? 0 : row + MoreAppsView.titleSpacing)
        #expect(abs(height - expected) < 1)
        let actual = view.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        #expect(abs(actual.height - expected) < 1)
      }
    }

    enum IconError: CaseIterable, Sendable {
      case cancellation, urlCancellation, serverFailure
    }

    @Test(arguments: IconError.allCases)
    func iconFallbackDistinguishesCancellationFromFailure(error: IconError) async throws {
      let loader = FailingIconLoader(error: error)
      let cell = MoreAppCardCell(frame: .zero)
      let app = MoreApp(
        id: "icon", bundleIdentifier: "com.example.icon", name: "Sample",
        iconURL: URL(string: "https://example.com/icon.png"),
        destinations: TestFixtures.app(platforms: [.current]).destinations, sortOrder: 0
      )
      cell.configure(with: app, configuration: .default, imageLoader: loader)
      let initial = try #require(labels(in: cell).first { $0.text == "S" })
      await loader.finished.wait()
      let cancelled = error != .serverFailure
      #expect(initial.isHidden == cancelled)
      let icon = try #require(initial.superview as? UIImageView)
      #expect((icon.image != nil) == cancelled)
    }

    private final class FailingIconLoader: MoreAppsImageLoading {
      let finished = AsyncTestSignal()
      let error: IconError

      init(error: IconError) { self.error = error }

      func image(for url: URL) async throws -> UIImage {
        defer { finished.signal() }
        switch error {
        case .cancellation: throw CancellationError()
        case .urlCancellation: throw URLError(.cancelled)
        case .serverFailure: throw URLError(.badServerResponse)
        }
      }

      func image(for url: URL, maximumPixelSize: Int) async throws -> UIImage {
        try await image(for: url)
      }
    }

    #if os(tvOS)
      @Test
      func partiallyScrolledCardsAreClippedWithinHost() async throws {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let row = MoreAppsView(configuration: .init(showsTitle: false))
        let neighbor = UIView(frame: CGRect(x: 500, y: 0, width: 300, height: 600))
        host.addSubview(neighbor)
        host.addSubview(row)
        row.frame = CGRect(x: 0, y: 0, width: 500, height: 400)
        let applied = AsyncTestSignal()
        row.snapshotDidApply = { applied.signal() }
        row.setApps(
          ["first", "second", "third"].map {
            TestFixtures.app(id: $0, bundleIdentifier: "example." + $0, platforms: [.tvOS])
          })
        await applied.wait()
        row.layoutIfNeeded()
        row.frame.size.height = row.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).height
        row.layoutIfNeeded()
        let list = try #require(row.viewportSubviews.compactMap { $0 as? UICollectionView }.first)
        list.setContentOffset(CGPoint(x: 250, y: 0), animated: false)
        list.layoutIfNeeded()
        let item = try #require(list.layoutAttributesForItem(at: IndexPath(item: 1, section: 0)))
        #expect(list.convert(item.frame, to: host).intersects(neighbor.frame))
        #expect(list.clipsToBounds)
        #expect(list.convert(list.bounds, to: host).maxX <= neighbor.frame.minX)

        list.setContentOffset(CGPoint(x: item.frame.minX, y: 0), animated: false)
        row.revealFocusedCard(at: item.indexPath, animated: false)
        list.layoutIfNeeded()
        let cell = try #require(list.cellForItem(at: item.indexPath) as? MoreAppCardCell)
        cell.applyFocus(true, reduceMotion: false)
        #expect(cell.transform.a > 1)
        #expect(list.bounds.contains(cell.frame))
      }

      @Test
      func transferringArtworkRestoresPreviousTitle() throws {
        let first = MoreAppsView()
        let second = MoreAppsView()
        let background = MoreAppsFocusedBackgroundView()
        let firstTitle = try #require(first.viewportSubviews.compactMap { $0 as? MoreAppsTitleLabel }.first)
        let secondTitle = try #require(second.viewportSubviews.compactMap { $0 as? MoreAppsTitleLabel }.first)
        first.focusedBackgroundView = background
        second.focusedBackgroundView = background
        #expect(first.focusedBackgroundView == nil)
        #expect(!firstTitle.showsBackdrop)
        #expect(firstTitle.textColor == .label)
        #expect(second.focusedBackgroundView === background)
        #expect(secondTitle.showsBackdrop)
        for row in [first, second] {
          row.frame = CGRect(x: 0, y: 0, width: 800, height: 500)
          row.layoutIfNeeded()
        }
        #expect(firstTitle.frame.minY == 0)
        #expect(secondTitle.frame.minY == MoreAppsTitleLabel.backdropVerticalPadding)
      }

      @Test
      func titleBackdropFitsHostBounds() throws {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 80))
        let title = MoreAppsTitleLabel()
        title.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(title)
        title.showsBackdrop = true
        let backdrop = try #require(host.subviews.first { $0 !== title })
        let left = title.leftAnchor.constraint(equalTo: host.leftAnchor)
        let right = title.rightAnchor.constraint(equalTo: host.rightAnchor)
        let top = title.topAnchor.constraint(equalTo: host.topAnchor)
        NSLayoutConstraint.activate([
          left, right, top,
          title.heightAnchor.constraint(equalToConstant: 48),
        ])
        for (start, end, offset) in [(0, 0, 0), (4, 32, 16), (32, 4, 32)] {
          left.constant = CGFloat(start)
          right.constant = -CGFloat(end)
          top.constant = CGFloat(offset)
          host.layoutIfNeeded()
          #expect(backdrop.frame.minX == max(0, title.frame.minX - 16))
          #expect(backdrop.frame.maxX == min(host.bounds.width, title.frame.maxX + 16))
          #expect(backdrop.frame.minY == max(0, title.frame.minY - 6))
          #expect(backdrop.frame.maxY == min(host.bounds.height, title.frame.maxY + 6))
        }
      }

      @Test
      func focusedCardFitsZeroAndAsymmetricInsets() {
        for (leading, trailing) in [(0, 0), (4, 16), (16, 4)] {
          let insets = NSDirectionalEdgeInsets(
            top: 8, leading: CGFloat(leading), bottom: 8, trailing: CGFloat(trailing)
          )
          let metrics = MoreAppsCardMetrics(
            traits: UITraitCollection(), availableWidth: 500 - insets.leading - insets.trailing,
            showsSubtitle: true
          )
          let cell = MoreAppCardCell(
            frame: CGRect(origin: CGPoint(x: insets.leading, y: 0), size: metrics.size)
          )
          cell.configure(
            with: TestFixtures.app(platforms: [.tvOS]), configuration: .init(contentInsets: insets),
            imageLoader: MoreAppsImageLoader.shared
          )
          cell.applyFocus(true, reduceMotion: false)
          let growth = cell.bounds.width * (cell.transform.a - 1) / 2
          #expect(growth <= insets.leading + 0.001)
          #expect(growth <= insets.trailing + 0.001)
          #expect(cell.contentView.layer.borderWidth > 0)
          #expect((cell.transform == .identity) == (leading == 0))
        }
      }

      @Test
      func focusFitsCustomSpacingAndResetsForReuse() {
        for gap: CGFloat in [0, 12, 28, MoreAppsConfiguration.default.cardSpacing] {
          let scale = MoreAppsCardMetrics.focusScale(width: 468, spacing: gap, edgeInset: 16, reduceMotion: false)
          #expect((scale - 1) * 468 <= gap)
          #expect(MoreAppsCardMetrics.focusScale(width: 468, spacing: gap, edgeInset: 16, reduceMotion: true) == 1)
        }
        let metrics = MoreAppsCardMetrics(
          traits: UITraitCollection(), availableWidth: 500 - 32, showsSubtitle: true
        )
        #expect(metrics.size.width == 468)
        #expect(MoreAppsCardMetrics.focusScale(width: 468, spacing: 26, edgeInset: 32, reduceMotion: false) == 1.05)
        let cell = MoreAppCardCell(frame: CGRect(origin: .zero, size: metrics.size))
        cell.configure(
          with: TestFixtures.app(platforms: [.tvOS]), configuration: .default,
          imageLoader: MoreAppsImageLoader.shared
        )
        cell.applyFocus(true, reduceMotion: false)
        #expect(cell.transform != .identity)
        #expect(cell.contentView.layer.borderWidth > 0)
        #expect(cell.layer.shadowOpacity > 0)
        cell.prepareForReuse()
        #expect(cell.contentView.layer.borderWidth == 0)
        #expect(cell.layer.shadowOpacity == 0)
        #expect(cell.transform == .identity)
      }

      @Test
      func releasedBackgroundRestoresTitleWithoutExplicitDetach() async throws {
        let view = MoreAppsView()
        let title = try #require(view.viewportSubviews.compactMap { $0 as? MoreAppsTitleLabel }.first)
        var background: MoreAppsFocusedBackgroundView? = MoreAppsFocusedBackgroundView()
        view.focusedBackgroundView = background
        #expect(title.showsBackdrop)
        let hidden = AsyncTestSignal()
        title.backdropDidHide = { hidden.signal() }
        background = nil
        #expect(view.focusedBackgroundView == nil)
        await hidden.wait()
        #expect(!title.showsBackdrop)
        #expect(title.textColor == .label)
      }

      @Test
      func backdropFollowsBackgroundAttachment() throws {
        let view = MoreAppsView()
        let background = MoreAppsFocusedBackgroundView()
        let title = try #require(view.viewportSubviews.compactMap { $0 as? MoreAppsTitleLabel }.first)
        view.focusedBackgroundView = background
        #expect(title.showsBackdrop)
        #expect(title.textColor == .white)
        view.focusedBackgroundView = nil
        #expect(!title.showsBackdrop)
        #expect(title.textColor == .label)
      }
    #else
      @Test
      func landscapeHostCanScrollToBothEndsOfAccessibilityRow() async {
        let scroll = UIScrollView(frame: CGRect(x: 0, y: 0, width: 568, height: 320))
        let row = MoreAppsView(configuration: .init(showsTitle: false))
        row.translatesAutoresizingMaskIntoConstraints = false
        row.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        scroll.addSubview(row)
        let content = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
          row.topAnchor.constraint(equalTo: content.topAnchor),
          row.bottomAnchor.constraint(equalTo: content.bottomAnchor),
          row.leadingAnchor.constraint(equalTo: content.leadingAnchor),
          row.trailingAnchor.constraint(equalTo: content.trailingAnchor),
          row.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
        ])
        let applied = AsyncTestSignal()
        row.snapshotDidApply = { applied.signal() }
        row.setApps([TestFixtures.app()])
        await applied.wait()
        row.updateTraitsIfNeeded()
        scroll.layoutIfNeeded()
        row.layoutIfNeeded()
        scroll.layoutIfNeeded()
        let offset = scroll.contentSize.height - scroll.bounds.height
        #expect(offset > 0)
        #expect(scroll.bounds.minY == row.frame.minY)
        scroll.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
        #expect(abs(scroll.bounds.maxY - row.frame.maxY) < 1)
      }

      @Test
      func actionHeightTracksDynamicTypeAtFixedWidth() {
        let standard = UITraitCollection(preferredContentSizeCategory: .large)
        let large = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let initial = MoreAppsCardMetrics.actionHeight(width: 120, traits: standard)
        #expect(MoreAppsCardMetrics.actionHeight(width: 120, traits: large) > initial)
        #expect(MoreAppsCardMetrics.actionHeight(width: 120, traits: standard) == initial)
      }

      @Test
      func narrowAccessibilityCardFitsMultilineAction() throws {
        let traits = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let metrics = MoreAppsCardMetrics(traits: traits, availableWidth: 180 - 32, showsSubtitle: true)
        let cell = MoreAppCardCell(frame: CGRect(origin: .zero, size: metrics.size))
        cell.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        cell.updateTraitsIfNeeded()
        cell.configure(
          with: TestFixtures.app(),
          configuration: .init(allowedCustomDeepLinkSchemes: ["sample"], selectionBehavior: .platformPresentation),
          imageLoader: MoreAppsImageLoader.shared
        )
        let caption = String(localized: "more_apps_open_or_view_action", bundle: .module)
        let action = try #require(labels(in: cell).first { $0.text == caption })
        #expect(action.numberOfLines == 0)
        cell.setNeedsLayout()
        cell.layoutIfNeeded()
        let textWidth = metrics.size.width - 2 * MoreAppsCardMetrics.contentInset
        #expect(action.bounds.width == textWidth)
        let fittingSize = action.sizeThatFits(
          CGSize(width: action.bounds.width, height: .greatestFiniteMagnitude)
        )
        #expect(action.bounds.height >= fittingSize.height)
        let font = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: traits)
        let required = MoreAppsCardMetrics.actionHeight(width: textWidth, traits: traits)
        #expect(required > ceil(font.lineHeight))
        let chrome =
          2 * MoreAppsCardMetrics.contentInset + MoreAppsCardMetrics.iconSize + MoreAppsCardMetrics.iconSpacing
        #expect(
          metrics.size.height >= chrome + required + 4
            * ceil(UIFont.preferredFont(forTextStyle: .headline, compatibleWith: traits).lineHeight) + 3
            * ceil(UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits).lineHeight))
      }

      @Test
      func narrowCardFitsInsetsAndAdaptsWhenResized() throws {
        let metrics = MoreAppsCardMetrics(
          traits: UITraitCollection(preferredContentSizeCategory: .large),
          availableWidth: 180 - 32, showsSubtitle: true
        )
        #expect(metrics.size.width == 148)
        #expect(metrics.stacked)
        let cell = MoreAppCardCell(frame: CGRect(origin: .zero, size: metrics.size))
        cell.configure(
          with: TestFixtures.app(), configuration: .default, imageLoader: MoreAppsImageLoader.shared
        )
        let stack = try #require(cell.contentView.subviews.compactMap { $0 as? UIStackView }.first)
        #expect(stack.axis == .vertical)
        cell.bounds.size.width = 340
        cell.setNeedsLayout()
        cell.layoutIfNeeded()
        #expect(stack.axis == .horizontal)
      }

      @Test
      func accessibilityLayoutUsesAvailableWidthAndMoreTitleLines() {
        let standard = MoreAppsCardMetrics(
          traits: UITraitCollection(preferredContentSizeCategory: .large),
          availableWidth: 358, showsSubtitle: true
        )
        let large = MoreAppsCardMetrics(
          traits: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge),
          availableWidth: 358, showsSubtitle: true
        )
        #expect(!standard.stacked)
        #expect(large.stacked)
        #expect(large.nameLines > standard.nameLines)
        #expect(large.subtitleLines == 3)
        #expect(large.size.width == 358)
        #expect(large.size.height > standard.size.height)
      }
    #endif
  }
#endif
