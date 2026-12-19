//
//  MoreAppsShelf+IOSAccent.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if os(iOS)
  import UIKit

  extension MoreAppsShelf {
    func applyAccent(to cell: UICollectionViewCell, selected: Bool) {
      cell.contentView.layer.borderColor = UIColor.systemBlue.resolvedColor(with: traitCollection).cgColor
      cell.contentView.layer.borderWidth = selected ? 1.5 : 0
      cell.contentView.backgroundColor =
        selected
        ? UIColor.systemBlue.withAlphaComponent(0.12) : .secondarySystemBackground
      if selected {
        cell.accessibilityTraits.insert(.selected)
      } else {
        cell.accessibilityTraits.remove(.selected)
      }
    }
  }
#endif
