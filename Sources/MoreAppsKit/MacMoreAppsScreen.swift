//
//  MacMoreAppsScreen.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if os(macOS)
  import SwiftUI
  import MoreAppsKitCore
  import MoreAppsNetworking

  /// A macOS catalog with one horizontal shelf per category.
  @MainActor
  public struct MoreAppsScreen: View {
    private struct Input: Hashable {
      let url: URL
      let focusedAppID: String?
      let schemes: Set<String>
    }

    private let input: Input
    private let onEvent: ((MoreAppsEvent) -> Void)?

    /// Changing the URL, initial focus or trusted schemes starts a new session.
    public init(
      url: URL, focusedAppID: String? = nil, allowedCustomDeepLinkSchemes: Set<String> = [],
      onEvent: ((MoreAppsEvent) -> Void)? = nil
    ) {
      input = Input(url: url, focusedAppID: focusedAppID, schemes: allowedCustomDeepLinkSchemes)
      self.onEvent = onEvent
    }

    /// Displays the remote catalog or its last valid cached response.
    public var body: some View {
      // The deferred factory must not retain the screen's original event callback.
      let url = input.url
      return MoreAppsView(
        provider: ScreenProvider(remote: RemoteJSONMoreAppsProvider(url: url)),
        focusedAppID: input.focusedAppID,
        configuration: .init(allowedCustomDeepLinkSchemes: input.schemes),
        imageLoader: MoreAppsImageLoader.shared, onEvent: onEvent
      ).id(input)
    }
  }

  public extension MoreAppsView {
    /// Creates a compact macOS banner from an unfiltered catalog.
    init(
      apps: [MoreApp], configuration: MoreAppsConfiguration = .default,
      onEvent: ((MoreAppsEvent) -> Void)? = nil
    ) {
      self.init(apps: apps, configuration: configuration, imageLoader: MoreAppsImageLoader.shared, onEvent: onEvent)
    }
  }
#endif
