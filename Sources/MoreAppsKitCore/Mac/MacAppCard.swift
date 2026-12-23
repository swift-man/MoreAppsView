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
    private struct Request: Hashable {
      let url: URL?
      let loader: ObjectIdentifier
    }
    @State private var hovered = false
    static let width: CGFloat = 304
    static let padding: CGFloat = 14
    static let iconSize: CGFloat = 56
    static let spacing: CGFloat = 12

    var body: some View {
      let caption = MoreAppsCardCaption.resolve(for: app, configuration: configuration)
      Button(action: select) {
        HStack(spacing: Self.spacing) {
          MacAppIcon(
            app: app, symbol: configuration.placeholderSystemImageName,
            loader: loader, activeSession: visible && intersects ? sessionID : nil
          )
          .id(Request(url: app.iconURL, loader: ObjectIdentifier(loader)))
          .frame(width: Self.iconSize, height: Self.iconSize)
          .clipShape(RoundedRectangle(cornerRadius: 12))
          .accessibilityHidden(true)
          MacAppCardText(
            name: app.name, subtitle: app.subtitle, showsSubtitle: configuration.showsSubtitle,
            action: caption.action, available: caption.available)
          Spacer(minLength: 0)
          if caption.available {
            Image(systemName: "arrow.up.right").foregroundStyle(.secondary).accessibilityHidden(true)
          }
        }
        .padding(Self.padding)
        .frame(width: Self.width, alignment: .leading)
        .background(
          hovered ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.09),
          in: RoundedRectangle(cornerRadius: configuration.cardCornerRadius)
        )
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .onHover { hovered = $0 }
      .disabled(!caption.available)
      .accessibilityValue(Text(verbatim: caption.action))
      .accessibilityHint(Text(verbatim: caption.hint ?? ""), isEnabled: caption.hint != nil)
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
    }
  }

  /// The card's text column. Tests measure `content` against the reserved height.
  @MainActor
  struct MacAppCardText: View {
    let name: String
    let subtitle: String?
    let showsSubtitle: Bool
    let action: String
    let available: Bool

    var body: some View {
      // A lazy row sizes itself from its first card. Reserve the tallest
      // text block so the height never depends on content or order.
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: " ").font(.headline).lineLimit(2, reservesSpace: true)
        if showsSubtitle {
          Text(verbatim: " ").lineLimit(2, reservesSpace: true)
        }
        Text(verbatim: " ").font(.footnote)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .hidden()
      .overlay(alignment: .leading) { content }
    }

    var content: some View {
      VStack(alignment: .leading, spacing: 4) {
        Text(name).font(.headline).lineLimit(2)
        // Never show more than the body reserved.
        if showsSubtitle, let subtitle {
          Text(subtitle).foregroundStyle(.secondary).lineLimit(2)
        }
        Text(verbatim: action)
          .font(.footnote)
          .foregroundStyle(available ? Color.accentColor : Color.secondary)
          .lineLimit(1)
          .accessibilityHidden(true)
      }
      // Wrapped lines can measure a fraction taller than the reserved ones.
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  @MainActor
  private struct MacAppIcon: View {
    let app: MoreApp
    let symbol: String
    let loader: any MoreAppsImageLoading
    let activeSession: Int?
    @State private var artwork: CGImage?
    @State private var failed = false

    var body: some View {
      Group {
        if let artwork {
          Image(decorative: artwork, scale: 2).resizable().scaledToFill()
        } else if app.iconURL == nil || failed,
          let initial = app.name.first(where: { !$0.isWhitespace })
            .flatMap({ String($0).localizedUppercase.first })
        {
          Text(String(initial)).font(.largeTitle).foregroundStyle(.secondary)
        } else {
          Image(systemName: symbol).font(.largeTitle).foregroundStyle(.secondary)
        }
      }
      .task(id: activeSession) {
        guard activeSession != nil, artwork == nil, let url = app.iconURL else { return }
        failed = false
        do {
          let image = try await loader.image(for: url, maximumPixelSize: 168)
          guard !Task.isCancelled else { return }
          artwork = image
        } catch is CancellationError {
          return
        } catch let error as URLError where error.code == .cancelled {
          return
        } catch {
          if !Task.isCancelled { failed = true }
        }
      }
    }
  }
#endif
