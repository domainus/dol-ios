import Foundation
import UIKit
import UniformTypeIdentifiers

/// Presents UIKit's `UIDocumentPickerViewController` directly on the top-most `UIViewController`
/// supporting three modes:
/// 1. **Create Sync File** (`forExporting:asCopy:false`) — creates `DoL-iCloud-Sync.json` anywhere in iCloud Drive and returns a live read/write security-scoped URL.
/// 2. **Link Existing Sync File** (`forOpeningContentTypes:[.json], asCopy:false`) — links an existing `DoL-iCloud-Sync.json` on another device.
/// 3. **Link Folder** (`forOpeningContentTypes:[.folder], asCopy:false`) — optional directory picker for local or supported folders.
@MainActor
final class FolderPickerPresenter: NSObject, UIDocumentPickerDelegate {
    static let shared = FolderPickerPresenter()

    private var onPicked: ((URL) -> Void)?
    private var onCancel: (() -> Void)?

    func presentCreateSyncFilePicker(
        initialFileURL: URL,
        onPicked: @escaping (URL) -> Void,
        onCancel: @escaping () -> Void
    ) {
        let picker = UIDocumentPickerViewController(forExporting: [initialFileURL], asCopy: false)
        present(picker, onPicked: onPicked, onCancel: onCancel)
    }

    func presentOpenSyncFilePicker(
        onPicked: @escaping (URL) -> Void,
        onCancel: @escaping () -> Void
    ) {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: false)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        present(picker, onPicked: onPicked, onCancel: onCancel)
    }

    func presentFolderPicker(
        onPicked: @escaping (URL) -> Void,
        onCancel: @escaping () -> Void
    ) {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        present(picker, onPicked: onPicked, onCancel: onCancel)
    }

    private func present(
        _ picker: UIDocumentPickerViewController,
        onPicked: @escaping (URL) -> Void,
        onCancel: @escaping () -> Void
    ) {
        guard let presenter = Self.topViewController() else {
            onCancel()
            return
        }
        self.onPicked = onPicked
        self.onCancel = onCancel
        picker.delegate = self
        presenter.present(picker, animated: true)
    }

    nonisolated func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let picked = urls.first
        Task { @MainActor in
            let pickHandler = self.onPicked
            let cancelHandler = self.onCancel
            self.onPicked = nil
            self.onCancel = nil
            if let picked {
                pickHandler?(picked)
            } else {
                cancelHandler?()
            }
        }
    }

    nonisolated func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Task { @MainActor in
            let cancelHandler = self.onCancel
            self.onPicked = nil
            self.onCancel = nil
            cancelHandler?()
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
