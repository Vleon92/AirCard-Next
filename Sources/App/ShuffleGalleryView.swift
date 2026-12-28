// SPDX-License-Identifier: GPL-3.0-only
//
// Local, per-card shuffle gallery. No artwork or card data is uploaded.
// Applying a shuffled design always goes through the existing crop preview
// and backup-aware AppModel.apply path.

import SwiftUI
import PhotosUI
import UIKit
import CryptoKit

@MainActor
struct ShuffleGalleryView: View {
    let cardID: String
    @EnvironmentObject private var model: AppModel
    @State private var entries: [URL] = []
    @State private var selection: [PhotosPickerItem] = []
    @State private var importing = false
    @State private var preview: Preview?
    @State private var message: String?
    @AppStorage(AutomaticShuffleSettings.targetKey) private var automaticTarget = ""

    private let limit = 30

    private struct Preview: Identifiable {
        let id: String
        let image: UIImage
    }

    // Hash the card identifier so the on-disk folder does not contain a
    // potentially sensitive pass identifier or permit path traversal.
    private var cardKey: String {
        Self.digest(Data(cardID.utf8))
    }

    private var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ShuffleGallery", isDirectory: true)
            .appendingPathComponent(cardKey, isDirectory: true)
    }

    private var lastKey: String { "AirCardNext.shuffle.last." + cardKey }

    private var card: WalletCard? {
        model.cards.first { $0.id == cardID }
    }

    var body: some View {
        List {
            Section {
                PhotosPicker(
                    selection: $selection,
                    maxSelectionCount: max(1, limit - entries.count),
                    matching: .images
                ) {
                    Label(L("Add designs"), systemImage: "photo.on.rectangle.angled")
                }
                .disabled(importing || model.busy || entries.count >= limit)

                Button {
                    prepareNext()
                } label: {
                    Label(L("Shuffle card face"), systemImage: "shuffle")
                }
                .disabled(importing || model.busy || entries.count < 2 || card == nil)

                Toggle(L("Enable Auto Shuffle shortcut for this card"), isOn: Binding(
                    get: { automaticTarget == cardKey },
                    set: { enabled in
                        if enabled { automaticTarget = cardKey }
                        else if automaticTarget == cardKey { automaticTarget = "" }
                    }
                ))
                .disabled(importing || model.busy || (automaticTarget != cardKey && (entries.count < 2 || card == nil)))

                if importing {
                    ProgressView(L("Importing designs…"))
                }
            } footer: {
                Text(L("Choose at least two designs. Images stay on this device. A random design will open in the preview; tap Write to apply it. The previous successful shuffle is not repeated."))
            }

            Section {
                ForEach(entries, id: \.lastPathComponent) { url in
                    HStack {
                        if let image = UIImage(contentsOfFile: url.path) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 110)
                                .clipShape(CardArtworkShape())
                        }
                        Text(L("Design") + " \(entries.firstIndex(of: url).map { $0 + 1 } ?? 1)")
                        Spacer()
                        if url.lastPathComponent == UserDefaults.standard.string(forKey: lastKey) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .accessibilityLabel(L("Last applied design"))
                        }
                    }
                }
                .onDelete { offsets in
                    guard !importing, !model.busy else { return }
                    for index in offsets {
                        do { try FileManager.default.removeItem(at: entries[index]) }
                        catch { message = error.localizedDescription }
                    }
                    reload()
                }
            } header: {
                Text("\(entries.count)/\(limit)")
            }
        }
        .navigationTitle(L("Shuffle gallery"))
        .navigationBarTitleDisplayMode(.inline)
        .task { reload() }
        .onChange(of: selection) { items in
            guard !items.isEmpty, !importing else { return }
            importing = true
            Task { await importDesigns(items) }
        }
        .sheet(item: $preview) { design in
            if let card {
                SkinPreviewSheet(card: card, image: design.image) { png in
                    Task {
                        if await model.apply(pngData: png, to: card) {
                            UserDefaults.standard.set(design.id, forKey: lastKey)
                            reload()
                        }
                    }
                }
            }
        }
        .overlay {
            if model.busy { BusyOverlay(title: model.busyTitle, log: model.log) }
        }
        .alert(Brand.name, isPresented: Binding(
            get: { message != nil || model.alertMessage != nil },
            set: { if !$0 { message = nil; model.alertMessage = nil } }
        )) {
            Button(L("OK")) { message = nil; model.alertMessage = nil }
        } message: {
            Text(message ?? model.alertMessage ?? "")
        }
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func reload() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            entries = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            ).filter { $0.pathExtension == "png" }.sorted {
                $0.lastPathComponent < $1.lastPathComponent
            }
        } catch {
            message = error.localizedDescription
        }
    }

    private func importDesigns(_ items: [PhotosPickerItem]) async {
        defer { selection = []; importing = false; reload() }
        var failed = 0
        var count = entries.count
        for item in items {
            guard count < limit else { break }
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data),
                      let png = Skins.png(from: Skins.normalize(image), size: Skins.cardSize) else {
                    failed += 1
                    continue
                }
                let destination = directory.appendingPathComponent(Self.digest(png) + ".png")
                if !FileManager.default.fileExists(atPath: destination.path) {
                    try png.write(to: destination, options: [.atomic, .completeFileProtection])
                    count += 1
                }
            } catch {
                failed += 1
            }
        }
        if failed > 0 {
            message = String(format: L("Could not import %d design(s)."), failed)
        }
    }

    private func prepareNext() {
        let last = UserDefaults.standard.string(forKey: lastKey)
        guard let id = ShuffleSelection.next(from: entries.map(\.lastPathComponent), excluding: last),
              let url = entries.first(where: { $0.lastPathComponent == id }),
              let image = UIImage(contentsOfFile: url.path) else {
            message = L("No other design is available. Add more images or remove unreadable entries.")
            return
        }
        preview = Preview(id: id, image: image)
    }
}
