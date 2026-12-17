import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SavedPlacesView: View {
    private enum ClearTarget: String, Identifiable {
        case favourites
        case history

        var id: Self { self }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var favouriteBeingRenamed: LocationTarget?
    @State private var favouriteName = ""
    @State private var clearTarget: ClearTarget?
    @State private var editMode: EditMode = .inactive
    @State private var isImportingFile = false
    @State private var isPastingLinks = false
    @State private var pastedLinks = ""
    @State private var isReadingImport = false
    @State private var importMessage: String?

    let favourites: [LocationTarget]
    let history: [LocationTarget]
    let shouldShowFavouriteReorderHint: Bool
    let isFavourite: (LocationTarget) -> Bool
    let onSelect: (LocationTarget) -> Void
    let onToggleFavourite: (LocationTarget) -> Void
    let onDeleteFavourite: (LocationTarget) -> Void
    let onMoveFavourites: (IndexSet, Int) -> Void
    let onDismissFavouriteReorderHint: () -> Void
    let onRenameFavourite: (LocationTarget, String) -> Void
    let onDeleteHistory: (LocationTarget) -> Void
    let onClearFavourites: () -> Void
    let onClearHistory: () -> Void
    let onImportFavourites: ([LocationTarget]) -> FavouriteImportResult
    let pendingImportFile: URL?
    let onTakePendingImportFile: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if favourites.isEmpty {
                        EmptySavedPlacesRow(
                            symbol: "heart",
                            message: "Tap the heart on any selected place to save it."
                        )
                    } else {
                        ForEach(favourites) { location in
                            SavedPlaceRow(
                                location: location,
                                symbol: "heart.fill",
                                isFavourite: true,
                                onSelect: { select(location) },
                                onToggleFavourite: { onToggleFavourite(location) }
                            )
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    onDeleteFavourite(location)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }

                                Button {
                                    beginRenaming(location)
                                } label: {
                                    Label("Rename", systemImage: "pencil")
                                }
                                .tint(.blue)
                            }
                        }
                        .onMove(perform: onMoveFavourites)
                    }
                } header: {
                    HStack {
                        Text("Favourites")
                        Spacer()
                        if !favourites.isEmpty {
                            Button("Clear") {
                                clearTarget = .favourites
                            }
                            .textCase(nil)
                        }
                    }
                } footer: {
                    if shouldShowFavouriteReorderHint && favourites.count >= 2 {
                        Text("Tap Edit to rearrange favourites.")
                    }
                }

                Section {
                    if history.isEmpty {
                        EmptySavedPlacesRow(
                            symbol: "clock",
                            message: "Places you use will appear here."
                        )
                    } else {
                        ForEach(history) { location in
                            SavedPlaceRow(
                                location: location,
                                symbol: "clock.fill",
                                isFavourite: isFavourite(location),
                                onSelect: { select(location) },
                                onToggleFavourite: { onToggleFavourite(location) }
                            )
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    onDeleteHistory(location)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("History")
                        Spacer()
                        if !history.isEmpty {
                            Button("Clear") {
                                clearTarget = .history
                            }
                                .textCase(nil)
                        }
                    }
                }
            }
            .environment(\.editMode, $editMode)
            .navigationTitle("Saved Places")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !favourites.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(editMode.isEditing ? "Done" : "Edit") {
                            if !editMode.isEditing {
                                onDismissFavouriteReorderHint()
                            }
                            editMode = editMode.isEditing ? .inactive : .active
                        }
                            .accessibilityLabel("Reorder favourites")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ShareLink(
                            item: FavouritesExport(locations: favourites),
                            preview: SharePreview(String(localized: "WrapPin Favourites"))
                        ) {
                            Label("Export Favourites", systemImage: "square.and.arrow.up")
                        }
                        .disabled(favourites.isEmpty)

                        Button {
                            isImportingFile = true
                        } label: {
                            Label("Import from File", systemImage: "doc")
                        }

                        Button {
                            Task { await importClipboard() }
                        } label: {
                            Label("Import from Clipboard", systemImage: "doc.on.clipboard")
                        }

                        Button {
                            pastedLinks = ""
                            isPastingLinks = true
                        } label: {
                            Label("Paste Map Links", systemImage: "link")
                        }
                    } label: {
                        if isReadingImport {
                            ProgressView()
                        } else {
                            Image(systemName: "square.and.arrow.down.on.square")
                        }
                    }
                    .accessibilityLabel("Import or Export Favourites")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .copyingFileImporter(
                isPresented: $isImportingFile,
                allowedContentTypes: [.json, .plainText, .commaSeparatedText, .text]
            ) { url in
                Task { await importFile(at: url) }
            }
            .onChange(of: pendingImportFile, initial: true) { _, file in
                guard let file else { return }
                onTakePendingImportFile()
                isPastingLinks = false
                Task {
                    // Let this screen finish appearing, or the result alert is dropped.
                    try? await Task.sleep(for: .milliseconds(700))
                    await importFile(at: file)
                    // Only clean up the copy iOS put in this app's inbox.
                    if file.deletingLastPathComponent().lastPathComponent.hasSuffix("Inbox") {
                        try? FileManager.default.removeItem(at: file)
                    }
                }
            }
            .sheet(isPresented: $isPastingLinks) {
                pasteLinksSheet
            }
            .alert(
                "Import Favourites",
                isPresented: Binding(
                    get: { importMessage != nil },
                    set: { if !$0 { importMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) { importMessage = nil }
            } message: {
                Text(importMessage ?? "")
            }
            .alert(
                "Rename Favourite",
                isPresented: Binding(
                    get: { favouriteBeingRenamed != nil },
                    set: { if !$0 { favouriteBeingRenamed = nil } }
                )
            ) {
                TextField("Favourite name", text: $favouriteName)
                Button("Cancel", role: .cancel) {
                    favouriteBeingRenamed = nil
                }
                Button("Save") {
                    guard let favouriteBeingRenamed else { return }
                    onRenameFavourite(favouriteBeingRenamed, favouriteName)
                    self.favouriteBeingRenamed = nil
                }
                .disabled(favouriteName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } message: {
                Text("Give this saved place a name that is easy to recognise.")
            }
            .confirmationDialog(
                clearConfirmationTitle,
                isPresented: Binding(
                    get: { clearTarget != nil },
                    set: { if !$0 { clearTarget = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button(clearConfirmationButton, role: .destructive) {
                    performClear()
                }
                Button("Cancel", role: .cancel) {
                    clearTarget = nil
                }
            } message: {
                Text(clearConfirmationMessage)
            }
        }
    }

    private var pasteLinksSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $pastedLinks)
                        .frame(minHeight: 200)
                        .font(.callout.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } footer: {
                    Text("Paste one map link or latitude,longitude per line. Apple Maps and Amap links, including short links, are supported. A name may come before the coordinates. The full text of an exported favourites file also works.")
                }
            }
            .navigationTitle("Paste Map Links")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { isPastingLinks = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isReadingImport {
                        ProgressView()
                    } else {
                        Button("Add") {
                            Task { await importText(pastedLinks) }
                        }
                        .disabled(pastedLinks.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .interactiveDismissDisabled(isReadingImport)
    }

    private func importFile(at url: URL) async {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            importMessage = String(localized: "The file could not be read.")
            return
        }
        await importData(data)
    }

    private func importData(_ data: Data) async {
        isReadingImport = true
        let parsed = await FavouritesFile.locations(from: data)
        isReadingImport = false
        finishImport(parsed.locations, failed: parsed.failed)
    }

    /// Reads a copied favourites file, or copied text containing its contents
    /// or map links.
    private func importClipboard() async {
        let pasteboard = UIPasteboard.general
        for provider in pasteboard.itemProviders
        where provider.hasItemConformingToTypeIdentifier(UTType.json.identifier) {
            let data: Data? = await withCheckedContinuation { continuation in
                _ = provider.loadDataRepresentation(
                    forTypeIdentifier: UTType.json.identifier
                ) { data, _ in
                    continuation.resume(returning: data)
                }
            }
            if let data {
                await importData(data)
                return
            }
        }
        await importData(Data((pasteboard.string ?? "").utf8))
    }

    private func importText(_ text: String) async {
        isReadingImport = true
        let parsed = await FavouritesFile.locations(from: Data(text.utf8))
        isReadingImport = false
        isPastingLinks = false
        finishImport(parsed.locations, failed: parsed.failed)
    }

    private func finishImport(_ locations: [LocationTarget], failed: Int) {
        guard !locations.isEmpty else {
            importMessage = String(localized: "No places were found to import.")
            return
        }
        var result = onImportFavourites(locations)
        result.failed = failed
        importMessage = result.summary
    }

    private func select(_ location: LocationTarget) {
        onSelect(location)
        dismiss()
    }

    private func beginRenaming(_ location: LocationTarget) {
        favouriteName = location.name
        favouriteBeingRenamed = location
    }

    private var clearConfirmationTitle: String {
        switch clearTarget {
        case .favourites: String(localized: "Clear all favourites?")
        case .history: String(localized: "Clear location history?")
        case nil: String(localized: "Clear saved places?")
        }
    }

    private var clearConfirmationButton: String {
        switch clearTarget {
        case .favourites: String(localized: "Clear Favourites")
        case .history: String(localized: "Clear History")
        case nil: String(localized: "Clear")
        }
    }

    private var clearConfirmationMessage: String {
        switch clearTarget {
        case .favourites: String(localized: "Every favourite will be removed. Your history will be kept.")
        case .history: String(localized: "Every recently used location will be removed. Your favourites will be kept.")
        case nil: String(localized: "This cannot be undone.")
        }
    }

    private func performClear() {
        switch clearTarget {
        case .favourites:
            onClearFavourites()
        case .history:
            onClearHistory()
        case nil:
            break
        }
        clearTarget = nil
    }
}

private struct SavedPlaceRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let location: LocationTarget
    let symbol: String
    let isFavourite: Bool
    let onSelect: () -> Void
    let onToggleFavourite: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onSelect) {
                HStack(spacing: 12) {
                    Image(systemName: symbol)
                        .foregroundStyle(symbol.hasPrefix("heart") ? .pink : .blue)
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(location.name)
                            .foregroundStyle(.primary)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        Text(location.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    }

                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(locationAccessibilityLabel)
            .accessibilityHint("Selects this location")

            Button(action: onToggleFavourite) {
                Image(systemName: isFavourite ? "heart.fill" : "heart")
                    .foregroundStyle(isFavourite ? .pink : .secondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFavourite ? "Remove from favourites" : "Add to favourites")
        }
    }

    private var locationAccessibilityLabel: String {
        guard !location.subtitle.isEmpty else { return location.name }
        return "\(location.name), \(location.subtitle)"
    }
}

private struct EmptySavedPlacesRow: View {
    let symbol: String
    let message: LocalizedStringKey

    var body: some View {
        Label(message, systemImage: symbol)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.vertical, 8)
    }
}
