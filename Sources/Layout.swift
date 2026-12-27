import Foundation

// The dimensions are terminal cells, excluding each surrounding divider.
enum Snapshot: Codable, Equatable {
    case leaf(width: Int, height: Int, path: String, name: String? = nil)
    case split(horizontal: Bool, children: [Snapshot])

    var firstPath: String {
        switch self {
        case .leaf(_, _, let path, _): return path
        case .split(_, let children): return children.first?.firstPath ?? ""
        }
    }

    var width: Int { extent(horizontal: true) }
    var height: Int { extent(horizontal: false) }

    private func extent(horizontal: Bool, minimum: Bool = false) -> Int {
        switch self {
        case .leaf(let w, let h, _, _):
            return minimum ? 1 : (horizontal ? w : h)
        case .split(let axis, let children):
            let sizes = children.map { $0.extent(horizontal: horizontal, minimum: minimum) }
            return axis == horizontal ? sizes.reduce(children.count - 1, +) : (sizes.max() ?? 0)
        }
    }

    // Validate persisted dimensions before doing any arithmetic on the tree.
    private var validSizes: Bool {
        switch self {
        case .leaf(let w, let h, _, _):
            return (1...65535).contains(w) && (1...65535).contains(h)
        case .split(_, let children):
            return children.count >= 2 && children.allSatisfy(\.validSizes)
        }
    }

    // Round cumulative boundary positions to avoid drifting by a cell per pane.
    func resized(width: Int, height: Int) throws -> Snapshot {
        guard (1...65535).contains(width), (1...65535).contains(height), validSizes else { throw EngineError.layout }
        switch self {
        case .leaf(_, _, let path, let name):
            return .leaf(width: width, height: height, path: path, name: name)
        case .split(let horizontal, let children):
            let space = (horizontal ? width : height) - children.count + 1
            let minimum = children.map { $0.extent(horizontal: horizontal, minimum: true) }
            var reserved = minimum.reduce(0,+)
            guard reserved <= space else { throw EngineError.layout }
            let weights = children.map { $0.extent(horizontal: horizontal) }
            let total = weights.reduce(0,+)
            var allocated = 0, cumulative = 0
            var result = [Snapshot]()
            for (i, child) in children.enumerated() {
                cumulative += weights[i]
                reserved -= minimum[i]
                let ideal = (space * cumulative + total / 2) / total
                let end = min(space - reserved, max(allocated + minimum[i], ideal))
                let length = end - allocated
                result.append(try child.resized(width: horizontal ? length : width,
                                                height: horizontal ? height : length))
                allocated = end
            }
            return .split(horizontal: horizontal, children: result)
        }
    }

    // tmux window_layout is the unzoomed tree. Each node starts with WxH,X,Y,
    // then either a pane number or a group delimited by {} (rows of panes) or [].
    static func parse(_ layout: Substring, paths: [Int: String], names: [Int: String] = [:]) throws -> Snapshot {
        guard let comma = layout.firstIndex(of: ",") else { throw EngineError.layout }
        var input = layout[layout.index(after: comma)...]
        var remaining = paths
        func number() throws -> Int {
            let digits = input.prefix(while: { $0.isNumber })
            guard let n = Int(digits) else { throw EngineError.layout }
            input.removeFirst(digits.count)
            return n
        }
        func expect(_ c: Character) throws {
            guard input.popFirst() == c else { throw EngineError.layout }
        }
        func node() throws -> Snapshot {
            let w = try number()
            try expect("x")
            let h = try number()
            try expect(",")
            _ = try number()
            try expect(",")
            _ = try number()
            guard let token = input.popFirst() else { throw EngineError.layout }
            if token == "," {
                let id = try number()
                guard let path = remaining.removeValue(forKey: id) else { throw EngineError.layout }
                return .leaf(width: w, height: h, path: path, name: names[id])
            }
            guard token == "[" || token == "{" else { throw EngineError.layout }
            var children = [try node()]
            while input.first == "," {
                input.removeFirst()
                children.append(try node())
            }
            try expect(token == "[" ? "]" : "}")
            return .split(horizontal: token == "{", children: children)
        }
        let result = try node()
        guard input.isEmpty, remaining.isEmpty else { throw EngineError.layout }
        return result
    }
}

extension Snapshot {
    func tmuxLayout(panes: [Int]) throws -> String {
        var ids = panes.makeIterator()
        func encode(_ node: Snapshot, x: Int, y: Int) throws -> String {
            let size = "\(node.width)x\(node.height),\(x),\(y)"
            switch node {
            case .leaf:
                guard let id = ids.next() else { throw EngineError.layout }
                return size + ",\(id)"
            case .split(let horizontal, let children):
                var dx = x, dy = y
                var groups = [String]()
                for child in children {
                    groups.append(try encode(child, x: dx, y: dy))
                    if horizontal { dx += child.width + 1 } else { dy += child.height + 1 }
                }
                let group = groups.joined(separator: ",")
                return size + (horizontal ? "{\(group)}" : "[\(group)]")
            }
        }
        let body = try encode(self, x: 0, y: 0)
        guard ids.next() == nil else { throw EngineError.layout }
        // tmux layout strings have a 16-bit rotate-and-add checksum prefix.
        let checksum = body.utf8.reduce(UInt16(0)) { (($0 >> 1) | ($0 << 15)) &+ UInt16($1) }
        return String(format: "%04x,", checksum) + body
    }
}
