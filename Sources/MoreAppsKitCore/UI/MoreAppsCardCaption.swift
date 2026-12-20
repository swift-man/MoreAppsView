//
//  MoreAppsCardCaption.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/20/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import Foundation

@MainActor
enum MoreAppsCardCaption {
  static func resolve(for app: MoreApp, configuration: MoreAppsConfiguration)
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
}
