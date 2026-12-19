//
//  MoreAppsExample.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if os(macOS)
  import MoreAppsKit
  import SwiftUI

  @MainActor
  struct MoreAppsExample: View {
    let catalogURL: URL
    let initialAppID: String?

    var body: some View {
      MoreAppsScreen(url: catalogURL, focusedAppID: initialAppID)
        .frame(minWidth: 420, minHeight: 300)
    }
  }
#endif
