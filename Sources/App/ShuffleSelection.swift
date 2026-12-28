// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// A shuffled choice must differ from the last successfully applied design.
enum ShuffleSelection {
    static func candidates(from ids: [String], excluding last: String?) -> [String] {
        Array(Set(ids)).sorted().filter { $0 != last }
    }

    static func next(from ids: [String], excluding last: String?) -> String? {
        candidates(from: ids, excluding: last).randomElement()
    }
}
