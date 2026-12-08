import SwiftUI

// Reusable pickers for the transaction sheet, matching the web app's primitives
// (web/src/ui/primitives.tsx: Segmented with tones, CategoryChips, AccountPicker, DayPicker).

// MARK: - Tile surface

/// A fixed-height selectable tile: a soft fill with a hairline at rest, an outline and soft fill in `tone`
/// when selected. Category tiles and account buttons share it so the two grids read as one family.
struct PickerTile<Content: View>: View {
    var isSelected: Bool
    var tone: Color
    var height: CGFloat
    var invalid = false
    /// Choices are reached with the arrow keys (see `rovingSelection`), so only "More" is its own Tab stop.
    var isTabStop = false
    var action: () -> Void
    @ViewBuilder var content: Content

    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: action) {
            content
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(shape.fill(fill))
                .overlay(shape.strokeBorder(stroke, lineWidth: isSelected ? 1.5 : 1))
                .contentShape(shape)
        }
        .buttonStyle(.pressScale)
        .focusable(isTabStop, interactions: .activate)
        .onHover { isHovered = $0 }
        .animation(.snappy(duration: 0.15), value: isSelected)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var fill: Color {
        if isSelected { return tone.opacity(0.14) }
        return Color.primary.opacity(isHovered ? 0.08 : 0.04)
    }

    private var stroke: Color {
        if isSelected { return tone }
        if invalid { return FT.expense.opacity(0.5) }
        return Color.primary.opacity(0.12)
    }
}

/// The "More" tile that opens the rest of a grid.
private struct MoreTile: View {
    var height: CGFloat
    var vertical: Bool
    var accessibilityDetail: String
    var action: () -> Void

    var body: some View {
        PickerTile(isSelected: false, tone: FT.accent, height: height, isTabStop: true, action: action) {
            let icon = Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold))
            let text = Text(L("More")).font(.system(size: 12))
            Group {
                if vertical {
                    VStack(spacing: 6) { icon; text }
                } else {
                    HStack(spacing: 6) { icon; text }
                }
            }
            .foregroundStyle(.secondary)
        }
        .accessibilityLabel("\(L("More")), \(accessibilityDetail)")
    }
}

// MARK: - Keyboard

extension View {
    /// A radio group on the keyboard: one Tab stop, arrows (and Home/End) move the selection,
    /// like the web app's `rovingRadio`.
    func rovingSelection<Key: Equatable>(_ keys: [Key], current: Key?, select: @escaping (Key) -> Void) -> some View {
        focusable(interactions: .activate)
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .home, .end]) { press in
                guard !keys.isEmpty else { return .ignored }
                let i = current.flatMap { c in keys.firstIndex(where: { $0 == c }) }
                let next: Int
                switch press.key {
                case .rightArrow, .downArrow: next = i.map { ($0 + 1) % keys.count } ?? 0
                case .leftArrow, .upArrow: next = i.map { ($0 - 1 + keys.count) % keys.count } ?? keys.count - 1
                case .home: next = 0
                default: next = keys.count - 1
                }
                select(keys[next])
                return .handled
            }
    }
}

// MARK: - Kind

/// Income / Expense / Transfer as one segmented row. The chosen option is filled in its own colour:
/// green for income, red for expense, the accent for a transfer.
struct KindSegmentedPicker: View {
    var selection: TransactionKind
    var onChange: (TransactionKind) -> Void
    @Namespace private var namespace

    static let order: [TransactionKind] = [.income, .expense, .transfer]

    static func tone(_ kind: TransactionKind) -> Color {
        switch kind {
        case .income: FT.income
        case .expense: FT.expense
        case .transfer: FT.accent
        }
    }

    var body: some View {
        SegmentTrack {
            ForEach(Self.order) { kind in
                let isSelected = kind == selection
                Button {
                    withAnimation(.snappy(duration: 0.28)) { onChange(kind) }
                } label: {
                    Text(L(kind.title))
                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? AnyShapeStyle(FT.accentForeground) : AnyShapeStyle(.primary))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Self.tone(kind))
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.pressScale)
                .focusable(false)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .rovingSelection(Self.order, current: selection) { kind in
            withAnimation(.snappy(duration: 0.28)) { onChange(kind) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Kind"))
    }
}

/// The quiet capsule track segmented rows sit in.
private struct SegmentTrack<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 2) { content }
            .padding(3)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }
}

// MARK: - Category

/// Categories as a three-column grid of equal tiles, icon over name. The `top` ones show first (plus the
/// current choice if it isn't among them); "More" opens all of `all` in the same grid. Picking one collapses it.
struct CategoryTilesPicker: View {
    var label: String
    var top: [Category]
    var all: [Category]
    var selection: Category
    /// Outline and fill of the chosen tile: red for expense, green for income.
    var tone: Color
    var onChange: (Category) -> Void

    @State private var expanded = false

    private static let tileHeight: CGFloat = 76
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    private var shown: [Category] {
        if expanded { return all }
        return top.contains(selection) || !all.contains(selection) ? top : top + [selection]
    }

    var body: some View {
        let shown = self.shown
        let hidden = all.count - shown.count
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(shown) { category in
                let isSelected = category == selection
                PickerTile(isSelected: isSelected, tone: tone, height: Self.tileHeight) {
                    pick(category)
                } content: {
                    VStack(spacing: 5) {
                        CategoryBadge(category: category, size: 28)
                        Text(category.label)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                    }
                    .padding(.horizontal, 4)
                }
                .accessibilityLabel(category.label)
            }
            if !expanded && hidden > 0 {
                MoreTile(
                    height: Self.tileHeight,
                    vertical: true,
                    accessibilityDetail: L("{n} other category|{n} other categories", ["n": hidden])
                ) {
                    withAnimation(.snappy) { expanded = true }
                }
            }
        }
        .rovingSelection(shown, current: selection) { onChange($0) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func pick(_ category: Category) {
        onChange(category)
        withAnimation(.snappy) { expanded = false }
    }
}

// MARK: - Account

/// One account button: an icon in the account's colour, its name, and a compact balance.
struct AccountChoice: Identifiable {
    /// nil is "No account".
    var key: UUID?
    var title: String
    var detail: String?
    var icon: String
    var tint: Color

    var id: String { key?.uuidString ?? "none" }
}

/// Accounts as equal-size buttons in a two-column grid: the first three of `ranked` (most used) plus "More",
/// which opens every choice. Up to four choices show as they are. The current choice stays visible even when it
/// isn't among the most used: it takes the third slot.
struct AccountButtonsPicker: View {
    var label: String
    var choices: [AccountChoice]
    var ranked: [UUID]
    var selection: UUID?
    var invalid = false
    var onChange: (UUID?) -> Void

    @State private var expanded = false

    private static let buttonHeight: CGFloat = 56
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 2)

    /// Choice keys, most used first; the rest (No account, New account…) keep their given order.
    private var order: [UUID?] {
        let keys = choices.map(\.key)
        let rankedKeys: [UUID?] = ranked.filter { id in keys.contains(id) }.map { $0 }
        return rankedKeys + keys.filter { key in !rankedKeys.contains(key) }
    }

    private var shown: [UUID?] {
        let order = self.order
        if expanded || order.count <= 4 { return order }
        var shown = Array(order.prefix(3))
        if order.contains(selection) && !shown.contains(selection) {
            shown = Array(shown.prefix(2)) + [selection]
        }
        return shown
    }

    var body: some View {
        let byKey = Dictionary(choices.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let shown = self.shown
        let hidden = choices.count - shown.count
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(shown, id: \.self) { key in
                if let choice = byKey[key] {
                    button(choice)
                }
            }
            if !expanded && hidden > 0 {
                MoreTile(
                    height: Self.buttonHeight,
                    vertical: false,
                    accessibilityDetail: L("{n} other account|{n} other accounts", ["n": hidden])
                ) {
                    withAnimation(.snappy) { expanded = true }
                }
            }
        }
        .rovingSelection(shown, current: selection) { onChange($0) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func button(_ choice: AccountChoice) -> some View {
        let isSelected = choice.key == selection
        return PickerTile(isSelected: isSelected, tone: FT.accent, height: Self.buttonHeight, invalid: invalid) {
            onChange(choice.key)
            withAnimation(.snappy) { expanded = false }
        } content: {
            HStack(spacing: 10) {
                Image(systemName: choice.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(choice.tint)
                    .frame(width: 30, height: 30)
                    .background(choice.tint.opacity(0.14), in: .rect(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(choice.title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let detail = choice.detail {
                        Text(detail)
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 10)
            .padding(.trailing, 12)
        }
        .help(choice.title)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Day

/// Today / Yesterday / a calendar button that opens a month view. `day` is a local midnight;
/// the time of day is the caller's business.
struct DayPicker: View {
    var label: String
    @Binding var day: Date
    @State private var isCalendarShown = false
    @Namespace private var namespace

    private enum Choice: Hashable { case today, yesterday, custom }

    var body: some View {
        let today = Date().startOfDay
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today) ?? today
        let current: Choice = day.isSameDay(as: today) ? .today : day.isSameDay(as: yesterday) ? .yesterday : .custom

        SegmentTrack {
            segment(L("Today"), icon: nil, isSelected: current == .today) { set(today) }
            segment(L("Yesterday"), icon: nil, isSelected: current == .yesterday) { set(yesterday) }
            // Its own Tab stop: the arrows move between Today and Yesterday, the calendar opens on Space.
            segment(current == .custom ? customLabel : L("Pick date"), icon: "calendar", isSelected: current == .custom, isTabStop: true) {
                isCalendarShown = true
            }
            .accessibilityLabel(current == .custom ? L("Pick date, {date} chosen", ["date": customLabel]) : L("Pick date"))
            .popover(isPresented: $isCalendarShown, arrowEdge: .bottom) {
                DatePicker(
                    label,
                    selection: Binding(get: { day }, set: { picked in
                        set(picked.startOfDay)
                        isCalendarShown = false
                    }),
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding(12)
            }
        }
        .rovingSelection([Choice.today, .yesterday], current: current) { choice in
            set(choice == .today ? today : yesterday)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private var customLabel: String {
        let sameYear = Calendar.current.component(.year, from: day) == Calendar.current.component(.year, from: Date())
        return sameYear ? L10n.shortDay(day) : "\(L10n.shortDay(day)) \(Calendar.current.component(.year, from: day))"
    }

    private func set(_ newDay: Date) {
        withAnimation(.snappy(duration: 0.28)) { day = newDay }
    }

    private func segment(_ title: String, icon: String?, isSelected: Bool, isTabStop: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 12, weight: .medium))
                }
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? AnyShapeStyle(FT.accentForeground) : AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background {
                if isSelected {
                    Capsule()
                        .fill(FT.accent)
                        .matchedGeometryEffect(id: "selection", in: namespace)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.pressScale)
        .focusable(isTabStop, interactions: .activate)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}
