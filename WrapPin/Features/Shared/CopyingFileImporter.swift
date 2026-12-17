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
    @State private var pickedURL: URL?

    func body(content: Content) -> some View {
        // Handled after the sheet has gone, so a result alert can be presented.
        content.sheet(isPresented: $isPresented, onDismiss: handlePickedFile) {
            CopyingDocumentPicker(contentTypes: allowedContentTypes) { url in
                pickedURL = url
                isPresented = false
            }
            .ignoresSafeArea()
        }
    }

    private func handlePickedFile() {
        guard let url = pickedURL else { return }
        pickedURL = nil
        onPick(url)
    }
}

private struct CopyingDocumentPicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let onFinish: (URL?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: contentTypes,
            asCopy: true
        )
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onFinish: (URL?) -> Void

        init(onFinish: @escaping (URL?) -> Void) {
            self.onFinish = onFinish
        }

        func documentPicker(
            _ controller: UIDocumentPickerViewController,
            didPickDocumentsAt urls: [URL]
        ) {
            onFinish(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onFinish(nil)
        }
    }
}
