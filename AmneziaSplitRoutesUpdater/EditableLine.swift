import Foundation

// One row of an editable list in Settings (extra source URLs, Additional Entries).
// Rows are found by a stable id, not by position: a text field that is being edited when its row is removed
// commits its text once more after the removal, and a position-based binding would then write past the end
// of the array ("Index out of range"). Writes to a row that is gone are ignored.
struct EditableLine: Identifiable, Equatable {
    let id: UUID
    var text: String
    // The row's checkbox: unchecked rows take no part in the merge.
    var enabled: Bool

    init(_ text: String, enabled: Bool = true, id: UUID = UUID()) {
        self.id = id
        self.text = text
        self.enabled = enabled
    }
}

extension Array where Element == EditableLine {
    init(texts: [String], enabled: [Bool] = []) {
        self = texts.enumerated().map { index, text in
            EditableLine(text, enabled: index < enabled.count ? enabled[index] : true)
        }
    }

    var texts: [String] { map(\.text) }
    var enabledFlags: [Bool] { map(\.enabled) }

    // True for a row that is gone.
    func isEnabled(_ id: UUID) -> Bool {
        first { $0.id == id }?.enabled ?? true
    }

    // Does nothing for a row that is gone.
    mutating func setEnabled(_ enabled: Bool, of id: UUID) {
        guard let index = firstIndex(where: { $0.id == id }) else { return }
        self[index].enabled = enabled
    }

    // Empty for a row that is gone.
    func text(of id: UUID) -> String {
        first { $0.id == id }?.text ?? ""
    }

    // Does nothing for a row that is gone.
    mutating func setText(_ text: String, of id: UUID) {
        guard let index = firstIndex(where: { $0.id == id }) else { return }
        self[index].text = text
    }

    mutating func remove(id: UUID) {
        removeAll { $0.id == id }
    }
}
