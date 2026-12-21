//
//  MoreAppsShelf+TVFocus.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if os(tvOS)
  import UIKit

  extension MoreAppsShelf {
    func indexPathForPreferredFocusedView(in collectionView: UICollectionView) -> IndexPath? {
      preferredID.flatMap { pathForApp($0) }
    }

    func collectionView(
      _ collectionView: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext,
      with coordinator: UIFocusAnimationCoordinator
    ) {
      updateFocusedCard(at: context.nextFocusedIndexPath)
    }

    func updateFocusedCard(at path: IndexPath?) {
      guard let path, let id = appID(at: path) else { return }
      preferredID = id
      onFocus?(id)
      if let frame = layoutAttributesForItem(at: path)?.frame,
        let inset = (collectionViewLayout as? UICollectionViewFlowLayout)?.sectionInset
      {
        scrollRectToVisible(
          frame.insetBy(dx: -min(inset.left, inset.right), dy: 0),
          animated: !UIAccessibility.isReduceMotionEnabled)
      }
    }
  }
#endif
