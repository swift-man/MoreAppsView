//
//  MacAppCard.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if os(macOS)
  import SwiftUI

  @MainActor
  struct MacAppCard: View {
    let app: MoreApp
    let configuration: MoreAppsConfiguration
    let loader: any MoreAppsImageLoading
    let select: () -> Void
    @State private var artwork: CGImage?
    @State private var hovered = false

    var body: some View {
      Button(action: select) {
        HStack(spacing: 12) {
          Group {
            if let artwork {
              Image(decorative: artwork, scale: 2).resizable().scaledToFill()
            } else {
              Image(systemName: configuration.placeholderSystemImageName)
                .font(.largeTitle).foregroundStyle(.secondary)
            }
          }
          .frame(width: 56, height: 56)
          .clipShape(RoundedRectangle(cornerRadius: 12))
          .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 4) {
            Text(app.name).font(.headline).lineLimit(2)
            if configuration.showsSubtitle, let subtitle = app.subtitle {
              Text(subtitle).foregroundStyle(.secondary).lineLimit(2)
            }
          }
          Spacer(minLength: 0)
          Image(systemName: "arrow.up.right").foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(14)
        .frame(width: 304, alignment: .leading)
        .background(
          hovered ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.09),
          in: RoundedRectangle(cornerRadius: configuration.cardCornerRadius)
        )
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .onHover { hovered = $0 }
      .accessibilityHint(Text("more_apps_open_hint", bundle: .module))
      .task(id: app.iconURL) {
        artwork = nil
        guard let url = app.iconURL else { return }
        let image = try? await loader.image(for: url, maximumPixelSize: 168)
        if !Task.isCancelled { artwork = image }
      }
    }
  }
#endif
