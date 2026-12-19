//
//  MoreAppsScreen.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import MoreAppsKitCore
import MoreAppsNetworking
import SwiftUI

struct ScreenProvider: ScreenCatalogProviding {
  private let makeRemote: @Sendable () -> RemoteJSONMoreAppsProvider

  // Defer Alamofire session creation until a load actually starts.
  init(remote: @autoclosure @escaping @Sendable () -> RemoteJSONMoreAppsProvider) {
    makeRemote = remote
  }

  func fetchApps() async throws -> [MoreApp] {
    try await screenCatalog().apps
  }

  func screenCatalog() async throws -> ScreenCatalog {
    try await makeRemote().screenCatalog()
  }
}

#if canImport(UIKit)
import UIKit

@MainActor
public extension MoreAppsScreenView {
  /// Loads a public HTTPS catalog, falling back to the last valid response for this URL.
  /// Pass a stable app ID to reveal it once when the screen opens.
  convenience init(url: URL, focusedAppID: String? = nil, allowedCustomDeepLinkSchemes: Set<String> = []) {
    self.init(
      provider: ScreenProvider(remote: RemoteJSONMoreAppsProvider(url: url)),
      focusedAppID: focusedAppID,
      configuration: MoreAppsConfiguration(
        allowedCustomDeepLinkSchemes: allowedCustomDeepLinkSchemes, selectionBehavior: .platformPresentation),
      imageLoader: MoreAppsImageLoader.shared, opener: DefaultMoreAppsOpener.shared)
  }
}

/// A complete, remote-backed catalog. Present it in a navigation destination or full-screen cover.
@MainActor
public struct MoreAppsScreen: View {
  private struct Input: Hashable {
    let url: URL
    let focusedAppID: String?
    let schemes: Set<String>
  }

  private let input: Input
  private let onEvent: ((MoreAppsEvent) -> Void)?

  /// Creates a screen. Changing the URL, initial target or trusted schemes starts a new session.
  public init(
    url: URL, focusedAppID: String? = nil, allowedCustomDeepLinkSchemes: Set<String> = [],
    onEvent: ((MoreAppsEvent) -> Void)? = nil
  ) {
    input = Input(url: url, focusedAppID: focusedAppID, schemes: allowedCustomDeepLinkSchemes)
    self.onEvent = onEvent
  }

  /// The catalog fills the proposed viewport and owns its scrolling.
  public var body: some View {
    Host(input: input, onEvent: onEvent).id(input)
  }

  private struct Host: UIViewRepresentable {
    let input: Input
    let onEvent: ((MoreAppsEvent) -> Void)?

    func makeUIView(context: Context) -> MoreAppsScreenView {
      let view = MoreAppsScreenView(
        url: input.url, focusedAppID: input.focusedAppID,
        allowedCustomDeepLinkSchemes: input.schemes)
      view.onEvent = onEvent
      return view
    }

    func updateUIView(_ uiView: MoreAppsScreenView, context: Context) {
      uiView.onEvent = onEvent
    }
  }
}
#endif
