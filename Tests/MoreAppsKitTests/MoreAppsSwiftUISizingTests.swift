//
//  MoreAppsSwiftUISizingTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/14/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import MoreAppsKit
  import SwiftUI
  import Testing
  import UIKit

  @MainActor
  struct MoreAppsSwiftUISizingTests {
    private struct Marker: UIViewRepresentable {
      let view: UIView
      func makeUIView(context: Context) -> UIView { view }
      func updateUIView(_ uiView: UIView, context: Context) {}
    }

    @Test
    func fixedHeightScrollsInsideSwiftUIFrame() throws {
      let marker = UIView()
      let host = UIHostingController(
        rootView: VStack(spacing: 0) {
          MoreAppsSwiftUIView(apps: [TestFixtures.app(platforms: [.current])])
            .frame(width: 500, height: 80)
          Marker(view: marker).frame(height: 10)
        }.dynamicTypeSize(.accessibility5)
      )
      host.safeAreaRegions = []
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 1000))
      window.rootViewController = host
      window.isHidden = false
      defer { window.isHidden = true }
      host.view.layoutIfNeeded()
      func findRow(in view: UIView) -> MoreAppsView? {
        if let row = view as? MoreAppsView { return row }
        for child in view.subviews {
          if let row = findRow(in: child) { return row }
        }
        return nil
      }
      let row = try #require(findRow(in: host.view))
      let viewport = try #require(row.subviews.compactMap { $0 as? UIScrollView }.first)
      let list = try #require(row.viewportSubviews.compactMap { $0 as? UICollectionView }.first)
      let boundary = marker.convert(marker.bounds, to: host.view).minY
      #expect(row.bounds.height == 80)
      #expect(row.convert(row.bounds, to: host.view).maxY <= boundary)
      let end = viewport.contentSize.height - viewport.bounds.height
      try #require(end > 0)
      viewport.setContentOffset(CGPoint(x: 0, y: end), animated: false)
      #expect(abs(list.convert(list.bounds, to: host.view).maxY - boundary) < 1)
    }

    @Test
    func siblingMovesWhenCatalogChanges() {
      let marker = UIView()
      func content(_ apps: [MoreApp]) -> some View {
        VStack(spacing: 0) {
          MoreAppsSwiftUIView(apps: apps)
          Marker(view: marker).frame(height: 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      }
      let host = UIHostingController(rootView: content([]))
      host.safeAreaRegions = []
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 1000))
      window.rootViewController = host
      window.isHidden = false
      defer { window.isHidden = true }
      func markerY() -> CGFloat {
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        return marker.convert(marker.bounds, to: host.view).minY
      }
      let initial = markerY()
      host.rootView = content([TestFixtures.app(platforms: [.current])])
      #expect(markerY() > initial)
      host.rootView = content([])
      #expect(markerY() == initial)
    }

    @Test
    func filteredCatalogCollapsesAndRestoresAtSameWidth() {
      let other: MoreAppsPlatform = MoreAppsPlatform.current == .iOS ? .tvOS : .iOS
      let filtered = [TestFixtures.app(platforms: [other])]
      let visible = [TestFixtures.app(platforms: [.current])]
      let host = UIHostingController(rootView: MoreAppsSwiftUIView(apps: filtered))
      host.safeAreaRegions = []
      let proposal = CGSize(width: 500, height: 1000)
      #expect(host.sizeThatFits(in: proposal).height == 0)
      host.rootView = MoreAppsSwiftUIView(apps: visible)
      #expect(host.sizeThatFits(in: proposal).height > 0)
      host.rootView = MoreAppsSwiftUIView(apps: [])
      #expect(host.sizeThatFits(in: proposal).height == 0)
      host.rootView = MoreAppsSwiftUIView(apps: [], configuration: .init(hidesWhenEmpty: false))
      #expect(host.sizeThatFits(in: proposal).height > 0)
    }
  }
#endif
