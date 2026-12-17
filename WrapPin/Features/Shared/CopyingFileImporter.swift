import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension View {
    /// Replaces `.fileImporter`, which opens files in place. When a signing
    /// tool leaves the bundle ID different from the provisioning profile's app
    /// ID, the system cannot hand such a file over and tapping it does nothing.
    /// Asking for a copy avoids that, because the copy lands in this app's own
    /// sandbox.
    func copyingFileImporter(
        isPresented: Binding<Bool>,
        allowedContentTypes: [UTType],
        onPick: @escaping (URL) -> Void
    ) -> some View {
        modifier(CopyingFileImporter(
            isPresented: isPresented,
            allowedContentTypes: allowedContentTypes,
            onPick: onPick
        ))
    }
}

private struct CopyingFileImporter: ViewModifier {
    @Binding var isPresented: Bool
    let allowedContentTypes: [UTType]
    let onPick: (URL) -> Void
    @State private var presenter = DocumentPickerPresenter()

    func body(content: Content) -> some View {
        content.onChange(of: isPresented) { _, shouldPresent in
            guard shouldPresent else { return }
            presenter.present(contentTypes: allowedContentTypes) { url in
                isPresented = false
                if let url { onPick(url) }
            }
        }
    }
}

/// Presents the picker directly rather than inside a SwiftUI sheet. The picker
/// dismisses itself, which tears such a sheet down, and the picked file could
/// then arrive after its delegate had gone. This object outlives the picker.
@MainActor
private final class DocumentPickerPresenter: NSObject, UIDocumentPickerDelegate {
    private var completion: ((URL?) -> Void)?

    func present(contentTypes: [UTType], completion: @escaping (URL?) -> Void) {
        self.completion = completion
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: contentTypes,
            asCopy: true
        )
        picker.allowsMultipleSelection = false
        picker.delegate = self
        Task {
            // Let the menu or button that asked for the picker close first.
            try? await Task.sleep(for: .milliseconds(150))
            guard let host = Self.topViewController() else {
                finish(nil)
                return
            }
            host.present(picker, animated: true)
        }
    }

    func documentPicker(
        _ controller: UIDocumentPickerViewController,
        didPickDocumentsAt urls: [URL]
    ) {
        let url = urls.first
        Task {
            // A result alert cannot appear until the picker has gone.
            for _ in 0..<20 where controller.presentingViewController != nil {
                try? await Task.sleep(for: .milliseconds(100))
            }
            finish(url)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finish(nil)
    }

    private func finish(_ url: URL?) {
        let completion = completion
        self.completion = nil
        completion?(url)
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed {
            top = next
        }
        return top
    }
}
