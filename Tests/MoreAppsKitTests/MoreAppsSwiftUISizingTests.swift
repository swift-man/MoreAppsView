//
//  MoreAppsSwiftUISizingTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/14/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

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
    let other: MoreAppsPlatform = .current == .iOS ? .tvOS : .iOS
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
