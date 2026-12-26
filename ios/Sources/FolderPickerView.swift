import Foundation
import UIKit
import UniformTypeIdentifiers

/// Presents UIKit's `UIDocumentPickerViewController(forOpeningContentTypes: [.folder])` directly on the
/// active top-most `UIViewController` (avoiding SwiftUI `.sheet` / `UIHostingController` interference
/// that can cause tapping **Open** inside iCloud Drive to do nothing).
@MainActor
final class FolderPickerPresenter: NSObject, UIDocumentPickerDelegate {
    static let shared = FolderPickerPresenter()

    private var onPicked: ((URL) -> Void)?
    private var onCancel: (() -> Void)?

    func presentFolderPicker(
        onPicked: @escaping (URL) -> Void,
        onCancel: @escaping () -> Void
    ) {
        guard let presenter = Self.topViewController() else {
            onCancel()
            return
        }
        self.onPicked = onPicked
        self.onCancel = onCancel

        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.delegate = self
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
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
