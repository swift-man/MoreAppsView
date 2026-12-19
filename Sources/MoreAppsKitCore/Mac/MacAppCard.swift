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
    let sessionID: Int
    let impress: () -> Void
    let select: () -> Void
    @State private var visible = false
    @State private var intersects = false
    @State private var visibleSession: Int?
    private struct Request: Equatable {
      let url: URL?
      let loader: ObjectIdentifier
    }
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
      .background {
        MacCardVisibility(session: sessionID) { shown in
          visible = shown
          visibleSession = shown ? sessionID : nil
        }
      }
      .onScrollVisibilityChange(threshold: 0.001) { intersects = $0 }
      .onChange(of: intersects ? visibleSession : nil, initial: true) { _, id in
        if id == sessionID { impress() }
      }
      .task(id: Request(url: visible && intersects ? app.iconURL : nil, loader: ObjectIdentifier(loader))) {
        artwork = nil
        guard visible, intersects, let url = app.iconURL else { return }
        let image = try? await loader.image(for: url, maximumPixelSize: 168)
        if !Task.isCancelled { artwork = image }
      }
    }
  }
#endif
