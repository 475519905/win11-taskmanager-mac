import SwiftUI
import AppKit

struct TCol {
    let id: String
    let title: String
    let width: CGFloat?          // nil = flexible
    var num = false
    var minWidth: CGFloat = 160
}

struct TCell {
    var text: String
    var heat: Int? = nil
    var dim = false
    var leaf = false
}

enum RowIcon { case none, image(NSImage), named(String) }

struct TRow: Identifiable {
    let id: String
    var group = false
    var level = 0
    var expandable = false
    var expanded = false
    var icon: RowIcon = .none
    var noChevronSpace = false
    var cells: [TCell]
}

struct FTable: View {
    @EnvironmentObject var s: Store
    let cols: [TCol]
    let rows: [TRow]
    var headValues: [String: String] = [:]
    let defaultSort: SortKey
    var multi = false
    var onToggle: (String) -> Void = { _ in }
    var onOpen: (String) -> Void = { _ in }
    var onMenu: (String, CGPoint) -> Void = { _, _ in }

    var body: some View {
        let p = s.pal
        VStack(spacing: 0) {
            header
            Rectangle().fill(p.divider).frame(height: 1)
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { r in
                        RowView(cols: cols, row: r, selected: s.selection.contains(r.id), onToggle: onToggle, onOpen: onOpen,
                                onSelect: { id, flags in
                                    var set = s.selection
                                    if multi && (flags.contains(.command) || flags.contains(.control)) {
                                        if set.contains(id) { set.remove(id) } else { set.insert(id) }
                                    } else { set = [id] }
                                    s.sel[s.page] = set
                                },
                                onMenu: { id, pt in
                                    if !s.selection.contains(id) { s.sel[s.page] = [id] }
                                    onMenu(id, pt)
                                })
                    }
                    if rows.isEmpty {
                        Text(t("noResults")).font(Fonts.ui(14)).foregroundStyle(p.text2).padding(40)
                    }
                }.padding(.bottom, 8)
            }
            .scrollIndicators(.automatic)
        }
    }

    private var header: some View {
        let p = s.pal
        let sort = s.sort[s.page] ?? defaultSort
        let two = cols.contains { headValues[$0.id] != nil }
        return HStack(spacing: 0) {
            ForEach(Array(cols.enumerated()), id: \.offset) { i, c in
                HeaderCell(col: c, first: i == 0, value: headValues[c.id], sorted: sort.key == c.id ? sort.asc : nil, two: two) {
                    let cur = s.sort[s.page] ?? defaultSort
                    s.sort[s.page] = SortKey(key: c.id, asc: cur.key == c.id ? !cur.asc : !c.num)
                }
                .frame(width: c.width).frame(minWidth: c.width == nil ? c.minWidth : nil, maxWidth: c.width == nil ? .infinity : nil)
                .overlay(alignment: .leading) { if i > 0 { Rectangle().fill(p.divider).frame(width: 1).padding(.vertical, 8) } }
            }
        }
        .padding(.trailing, NSScroller.preferredScrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0)
        .frame(height: two ? 56 : 40)
    }
}

struct HeaderCell: View {
    @EnvironmentObject var s: Store
    let col: TCol
    let first: Bool
    let value: String?
    let sorted: Bool?
    let two: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        let p = s.pal
        VStack(alignment: col.num ? .trailing : .leading, spacing: 0) {
            Spacer(minLength: 0)
            if let v = value { Text(v).font(Fonts.ui(14, .semibold)).foregroundStyle(p.text1) }
            Text(col.title).font(Fonts.ui(12)).foregroundStyle(p.text2).lineLimit(1).truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: two ? (col.num ? .bottomTrailing : .bottomLeading) : (col.num ? .trailing : .leading))
        .padding(.leading, first ? 24 : 10).padding(.trailing, 10).padding(.bottom, two ? 6 : 0)
        .overlay(alignment: .top) { if let asc = sorted { FIcon(name: asc ? "sortUp" : "sortDown", color: p.text2).padding(.top, 1) } }
        .background(hover ? p.subtleHover : .clear)
        .contentShape(Rectangle()).onHover { hover = $0 }.onTapGesture(perform: action)
    }
}

struct RowView: View {
    @EnvironmentObject var s: Store
    let cols: [TCol]
    let row: TRow
    let selected: Bool
    let onToggle: (String) -> Void
    let onOpen: (String) -> Void
    let onSelect: (String, NSEvent.ModifierFlags) -> Void
    let onMenu: (String, CGPoint) -> Void
    @State private var hover = false

    var body: some View {
        let p = s.pal
        HStack(spacing: 0) {
            ForEach(Array(cols.enumerated()), id: \.offset) { i, c in
                cell(i, c).frame(width: c.width).frame(minWidth: c.width == nil ? c.minWidth : nil, maxWidth: c.width == nil ? .infinity : nil, maxHeight: .infinity)
            }
        }
        .frame(height: row.group ? 40 : 32)
        .background(row.group ? Color.clear : (selected ? (hover ? p.rowSelHover : p.rowSel) : (hover ? p.rowHover : .clear)))
        .onHover { hover = $0 }
        .overlay {
            if !row.group {
                MouseCatcher(onLeft: { clicks, flags, local, _ in
                    let chevX = 12 + CGFloat(row.level) * 28
                    if row.expandable && local.x >= chevX && local.x <= chevX + 24 { onToggle(row.id); return }
                    if clicks == 2 { onOpen(row.id) } else { onSelect(row.id, flags) }
                }, onRight: { _, win in onMenu(row.id, win) })
            }
        }
    }

    @ViewBuilder
    private func cell(_ i: Int, _ c: TCol) -> some View {
        let p = s.pal
        let cell = i < row.cells.count ? row.cells[i] : TCell(text: "")
        if i == 0 {
            HStack(spacing: 0) {
                if !row.noChevronSpace {
                    ZStack {
                        if row.expandable { FIcon(name: row.expanded ? "chevronDown" : "chevronRight", size: 12, color: p.text2) }
                    }.frame(width: 24, height: 24)
                }
                switch row.icon {
                case .image(let img): Image(nsImage: img).resizable().interpolation(.high).frame(width: 16, height: 16).padding(.leading, row.noChevronSpace ? 0 : 4).padding(.trailing, 12)
                case .named(let n): FIcon(name: n, color: p.text2).padding(.leading, row.noChevronSpace ? 0 : 4).padding(.trailing, 12)
                case .none: EmptyView()
                }
                Text(cell.text).font(Fonts.ui(14, row.group ? .semibold : .regular)).foregroundStyle(p.text1).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.leading, row.group ? 16 : (row.noChevronSpace ? 16 : 12 + CGFloat(row.level) * 28))
            .padding(.trailing, 10)
            .frame(maxHeight: .infinity, alignment: row.group ? .bottom : .center).padding(.bottom, row.group ? 6 : 0)
        } else {
            HStack(spacing: 6) {
                if c.num { Spacer(minLength: 0) }
                Text(cell.text).font(Fonts.ui(14)).monospacedDigit().foregroundStyle(cell.dim ? p.text2 : p.text1).lineLimit(1).truncationMode(.tail)
                if cell.leaf { FIcon(name: "leaf", color: p.leaf) }
                if !c.num { Spacer(minLength: 0) }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(cell.heat.map { p.heat[$0] } ?? .clear)
        }
    }
}
