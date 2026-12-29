/// Works out where an item that was pulled out of the hidden section belongs when it goes back.
/// Orders run left to right and end at the separator. Pure logic, so it needs neither AppKit nor a menu bar.
enum HomeOrder {
    enum Spot<Item> {
        case leftOf(Item)
        case rightOf(Item)
        case separator
    }

    /// An item that is currently out, with the hidden section's order as it was when the item left.
    struct Away<Item> {
        let item: Item
        let order: [Item]
    }

    /// The place next to the nearest neighbour that is still in the hidden section. The separator counts as the
    /// right-most neighbour, so it is also the answer when nobody else is left or the item is not in `order`.
    static func spot<Item>(for item: Item, in order: [Item], same: (Item, Item) -> Bool,
                           isPresent: (Item) -> Bool) -> Spot<Item> {
        guard let index = order.firstIndex(where: { same($0, item) }) else { return .separator }
        var distance = 1
        while index + distance < order.count {
            let right = order[index + distance]
            if isPresent(right) { return .leftOf(right) }
            if index >= distance {
                let left = order[index - distance]
                if isPresent(left) { return .rightOf(left) }
            }
            distance += 1
        }
        // The separator and a left neighbour can be equally near; both describe the same gap.
        return .separator
    }

    /// The hidden section's order as if every item that is out were back in its place. Without this, two
    /// neighbours that are out together would not know which side of each other they belong on.
    static func complete<Item>(present: [Item], away: [Away<Item>], same: (Item, Item) -> Bool) -> [Item] {
        var result = present
        func index(of item: Item) -> Int? { result.firstIndex { same($0, item) } }
        for entry in away where index(of: entry.item) == nil {
            switch spot(for: entry.item, in: entry.order, same: same, isPresent: { index(of: $0) != nil }) {
            case .leftOf(let neighbour): result.insert(entry.item, at: index(of: neighbour) ?? result.count)
            case .rightOf(let neighbour): result.insert(entry.item, at: index(of: neighbour).map { $0 + 1 } ?? result.count)
            case .separator: result.append(entry.item)
            }
        }
        return result
    }
}
