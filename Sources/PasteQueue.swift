import Combine
import Foundation

enum PasteQueueOrder: String, CaseIterable, Codable {
    case fifo
    case lifo

    var badge: String {
        switch self {
        case .fifo: return "FIFO"
        case .lifo: return "LIFO"
        }
    }
}

/// Local sequential paste queue (FIFO / LIFO).
/// Holds only item UUIDs that already passed PrivacyFilter; requires zero extra macOS permissions.
final class PasteQueue: ObservableObject {
    @Published private(set) var isRecording: Bool = false
    @Published var order: PasteQueueOrder = .fifo
    @Published private(set) var itemIDs: [UUID] = []

    var count: Int { itemIDs.count }
    var isEmpty: Bool { itemIDs.isEmpty }
    var isActive: Bool { isRecording || !itemIDs.isEmpty }

    func setRecording(_ active: Bool) {
        if isRecording != active {
            isRecording = active
        }
    }

    func toggleRecording() {
        isRecording.toggle()
    }

    func setOrder(_ newOrder: PasteQueueOrder) {
        if order != newOrder {
            order = newOrder
        }
    }

    func toggleOrder() {
        order = (order == .fifo) ? .lifo : .fifo
    }

    func enqueue(_ itemID: UUID) {
        itemIDs.append(itemID)
    }

    func contains(_ itemID: UUID) -> Bool {
        itemIDs.contains(itemID)
    }

    /// 1-based next-paste position of the item in the queue under the current FIFO/LIFO order.
    func position(of itemID: UUID) -> Int? {
        switch order {
        case .fifo:
            guard let idx = itemIDs.firstIndex(of: itemID) else { return nil }
            return idx + 1
        case .lifo:
            guard let idx = itemIDs.lastIndex(of: itemID) else { return nil }
            return itemIDs.count - idx
        }
    }

    /// Removes the next valid item ID according to FIFO or LIFO.
    /// Automatically turns off recording when the queue becomes empty.
    func dequeueNext(validIDs: Set<UUID>? = nil) -> UUID? {
        if let validIDs {
            prune(keeping: validIDs)
        }
        guard !itemIDs.isEmpty else {
            if isRecording {
                isRecording = false
            }
            return nil
        }

        let nextID: UUID
        switch order {
        case .fifo:
            nextID = itemIDs.removeFirst()
        case .lifo:
            nextID = itemIDs.removeLast()
        }

        if itemIDs.isEmpty && isRecording {
            isRecording = false
        }
        return nextID
    }

    func remove(_ itemID: UUID) {
        guard itemIDs.contains(itemID) else { return }
        itemIDs.removeAll { $0 == itemID }
    }

    func prune(keeping validIDs: Set<UUID>) {
        let filtered = itemIDs.filter { validIDs.contains($0) }
        if filtered.count != itemIDs.count {
            itemIDs = filtered
        }
    }

    func clear() {
        if !itemIDs.isEmpty {
            itemIDs.removeAll()
        }
        if isRecording {
            isRecording = false
        }
    }
}
