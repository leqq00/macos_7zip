import AppKit

// Collection
extension ArchiveWindowController {
    // MARK: - NSCollectionViewDataSource / Delegate

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        gridItems.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: GridItem.identifier, for: indexPath) as! GridItem
        if indexPath.item < gridItems.count {
            item.configure(node: gridItems[indexPath.item])
        }
        return item
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        updateStatus()
        guard let idx = indexPaths.first?.item, idx < gridItems.count else { return }
        updatePreview(for: gridItems[idx])
    }

    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
        updateStatus()
    }
}
