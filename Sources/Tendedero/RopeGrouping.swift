import Foundation

extension Pegged {
    var ropeGroupKind: RopeGroupKind? {
        if noteID != nil { return .notes }
        return isRecording ? nil : .images
    }
}

struct RopeGroup {
    let kind: RopeGroupKind
    /// Left to right within this stack. Newly hung items lead by default.
    let members: [Pegged]
    let expanded: Bool

    var id: UUID { kind.id }
    var cover: Pegged { members[0] }
}

/// A projection of the rope. Group controls occupy display slots only and
/// never enter the stored item order, drag operations, or clear/undo batches.
struct RopePresentation {
    let groups: [RopeGroup]
    let slotIDs: [UUID]
    private let indices: [UUID: Int]
    private let collapsedMembers: [UUID: UUID]

    init(items: [Pegged], rules: [RopeGroupKind: RopeFoldRule], expanded: RopeGroupKind?) {
        let members = Dictionary(grouping: items.filter { !$0.falling }, by: \.ropeGroupKind)
        groups = RopeGroupKind.allCases.compactMap { kind in
            guard let matching = members[kind], rules[kind]?.groups(matching.count) == true else { return nil }
            return RopeGroup(kind: kind, members: matching.reversed(), expanded: expanded == kind)
        }
        let groupsByKind = Dictionary(uniqueKeysWithValues: groups.map { ($0.kind, $0) })
        var slots: [UUID] = []
        var collapsed: [UUID: UUID] = [:]
        var placed = Set<RopeGroupKind>()
        for item in items where !item.falling {
            guard let kind = item.ropeGroupKind, let group = groupsByKind[kind] else {
                slots.append(item.id)
                continue
            }
            // Keep the original stack slot even when the newest card changes.
            if placed.insert(kind).inserted {
                if group.expanded {
                    slots.append(contentsOf: group.members.map(\.id))
                } else {
                    slots.append(group.id)
                }
            }
            if !group.expanded { collapsed[item.id] = group.id }
        }
        slotIDs = slots
        var slotIndices = Dictionary(uniqueKeysWithValues: slots.enumerated().map { ($1, $0) })
        for group in groups where group.expanded {
            slotIndices[group.id] = slotIndices[group.cover.id]
        }
        indices = slotIndices
        collapsedMembers = collapsed
    }

    func slot(for id: UUID) -> UUID { collapsedMembers[id] ?? id }
    func index(for id: UUID) -> Int? { indices[slot(for: id)] }
    func hides(_ id: UUID) -> Bool { collapsedMembers[id] != nil }
    func scrollLimit(visible: Int) -> CGFloat { CGFloat(max(0, slotIDs.count - visible)) * Layout.spacing }

    /// Side actions and Quick Look follow the on-screen slots, treating a
    /// collapsed stack as one contiguous block of real items.
    func orderedItems(from items: [Pegged]) -> [Pegged] {
        let live = items.filter { !$0.falling }
        guard !groups.isEmpty else { return live }
        let byID = Dictionary(uniqueKeysWithValues: live.map { ($0.id, $0) })
        var ordered: [Pegged] = []
        for id in slotIDs {
            if let item = byID[id] {
                ordered.append(item)
            } else if let group = groups.first(where: { $0.id == id }) {
                ordered.append(contentsOf: group.members.compactMap { byID[$0.id] })
            }
        }
        return ordered
    }
}
