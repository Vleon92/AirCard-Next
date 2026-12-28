// SPDX-License-Identifier: GPL-3.0-only
// Experimental, explicitly enabled per-card artwork shortcut.
import AppIntents
import Foundation
import UIKit
import CryptoKit

enum AutomaticShuffleSettings {
    static let targetKey = "AirCardNext.shuffle.automaticTarget"

    static func key(for cardID: String) -> String {
        SHA256.hash(data: Data(cardID.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func directory(for key: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ShuffleGallery", isDirectory: true)
            .appendingPathComponent(key, isDirectory: true)
    }

    static func lastKey(for key: String) -> String {
        "AirCardNext.shuffle.last." + key
    }
}

private enum AutomaticShuffleError: LocalizedError {
    case notConfigured, unavailable, busy, noDesign, writeFailed
    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Enable the shortcut for a card in its Shuffle gallery first."
        case .unavailable: return "The selected card or its gallery is unavailable. Unlock the iPhone and try again."
        case .busy: return "AirCard Next is already working. Try again later."
        case .noDesign: return "At least two readable designs are required."
        case .writeFailed: return "Artwork could not be verified. Open AirCard Next for details."
        }
    }
}

@MainActor
private enum AutomaticShuffleRunner {
    static var running = false
    static func run() async throws {
        guard !running else { throw AutomaticShuffleError.busy }
        let defaults = UserDefaults.standard
        guard let key = defaults.string(forKey: AutomaticShuffleSettings.targetKey),
              key.count == 64, key.allSatisfy({ $0.isHexDigit }) else {
            throw AutomaticShuffleError.notConfigured
        }
        let model = AppModel.shared
        guard !model.busy else { throw AutomaticShuffleError.busy }
        running = true
        defer { running = false }

        // Do not change file-protection settings or retry while locked.
        let directory = AutomaticShuffleSettings.directory(for: key)
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let pngs = urls.filter { $0.pathExtension == "png" }
        guard pngs.count >= 2 else { throw AutomaticShuffleError.noDesign }
        let last = defaults.string(forKey: AutomaticShuffleSettings.lastKey(for: key))
        guard let next = ShuffleSelection.next(from: pngs.map(\.lastPathComponent), excluding: last),
              let url = pngs.first(where: { $0.lastPathComponent == next }),
              let data = try? Data(contentsOf: url), UIImage(data: data) != nil else {
            throw AutomaticShuffleError.unavailable
        }

        await model.rescan()
        guard defaults.string(forKey: AutomaticShuffleSettings.targetKey) == key,
              model.errorText == nil,
              let card = model.cards.first(where: { AutomaticShuffleSettings.key(for: $0.id) == key }) else {
            throw AutomaticShuffleError.unavailable
        }
        guard !model.busy else { throw AutomaticShuffleError.busy }
        // Reuse the same verified artwork-only write and backup path as the manual gallery.
        guard await model.apply(pngData: data, to: card) else {
            throw AutomaticShuffleError.writeFailed
        }
        defaults.set(next, forKey: AutomaticShuffleSettings.lastKey(for: key))
        model.alertMessage = nil
    }
}

struct AutoShuffleCardFaceIntent: AppIntent {
    static var title: LocalizedStringResource = "Shuffle card face automatically"
    static var description = IntentDescription("Apply another saved design to the card you explicitly enabled in Shuffle gallery.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await AutomaticShuffleRunner.run()
        return .result(dialog: "Card artwork updated. Wallet may need to be reopened to show it.")
    }
}

struct AirCardShuffleShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AutoShuffleCardFaceIntent(),
            phrases: ["Shuffle card face in \(.applicationName)"],
            shortTitle: "Auto Shuffle",
            systemImageName: "shuffle"
        )
    }
}
