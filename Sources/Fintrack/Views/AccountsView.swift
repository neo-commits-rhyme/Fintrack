import SwiftUI

/// Accounts: cash, cards and bank accounts with live balances derived from
/// linked transactions and transfers.
struct AccountsView: View {
    @Environment(AppStore.self) private var store

    @State private var isAddSheetPresented = false
    @State private var editingAccount: Account? = nil
    @State private var pendingDeletion: Account? = nil

    var body: some View {
        FTScreen(L("Accounts")) {
            Button {
                isAddSheetPresented = true
            } label: {
                Label(L("New account"), systemImage: "plus")
            }
            .buttonStyle(.glassProminent)
        } content: {
            if store.accounts.isEmpty {
                GlassCard {
                    VStack(spacing: 0) {
                        EmptyStateView(
                            icon: "creditcard",
                            title: L("No accounts yet"),
                            message: L("Add your cash, cards and bank accounts to see where your money lives. Transfers move balances between them.")
                        )
                        Button {
                            isAddSheetPresented = true
                        } label: {
                            Label(L("New account"), systemImage: "plus")
                        }
                        .buttonStyle(.glassProminent)
                        // Tucked under the message, inside the empty state's own bottom margin.
                        .padding(.top, -26)
                        .padding(.bottom, 30)
                    }
                }
            } else {
                summaryCard

                let accounts = store.accounts
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 280), spacing: FT.gridSpacing, alignment: .top)],
                    spacing: FT.gridSpacing
                ) {
                    ForEach(Array(accounts.enumerated()), id: \.element.id) { index, account in
                        AccountCard(
                            account: account,
                            isFirst: index == 0,
                            isLast: index == accounts.count - 1,
                            onEdit: { editingAccount = account },
                            onDelete: { pendingDeletion = account }
                        )
                    }
                }
            }
        }
        .animation(.snappy, value: store.accounts)
        .sheet(isPresented: $isAddSheetPresented) {
            AccountEditorSheet(account: nil, defaultCurrency: store.displayCurrency)
        }
        .sheet(item: $editingAccount) { account in
            AccountEditorSheet(account: account, defaultCurrency: store.displayCurrency)
        }
        .confirmationDialog(
            L("Delete account?"),
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { account in
            Button(L("Delete “{name}”", ["name": account.name]), role: .destructive) {
                store.deleteAccount(id: account.id)
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: { account in
            Text(L("Transactions and transfers that used “{name}” are kept, but lose their link to it. This cannot be undone.", ["name": account.name]))
        }
    }

    private var summaryCaption: String {
        let excluded = store.accounts.count { !$0.includeInTotal }
        var parts: [String] = []
        // The converted total only adds information when more than one currency is counted.
        if store.balancesByCurrency.count > 1 {
            parts.append(L("≈ {amount} at your rates", ["amount": store.format(store.totalAccountsBalance, in: store.displayCurrency)]))
        }
        if excluded > 0 {
            parts.append(L("{n} not counted|{n} not counted", ["n": excluded]))
        }
        return parts.joined(separator: " · ")
    }

    private var summaryCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Across all accounts"))
                    .font(FT.captionFont)
                    .foregroundStyle(.secondary)
                BalanceSplitView(primarySize: 30)
                let caption = summaryCaption
                if !caption.isEmpty {
                    Text(caption)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}

// MARK: - Account card

private struct AccountCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    var account: Account
    var isFirst: Bool
    var isLast: Bool
    var onEdit: () -> Void
    var onDelete: () -> Void
    @State private var isPaying = false
    @State private var isBorrowing = false

    var body: some View {
        let balance = store.balance(of: account)
        let shape = RoundedRectangle(cornerRadius: FT.cardRadius, style: .continuous)

        GlassCard(padding: 0) {
            content(balance: balance)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    // A coloured account carries its colour across the whole card, stronger at the top.
                    if let tint = account.color?.color {
                        shape.fill(LinearGradient(
                            colors: [tint.opacity(0.28), tint.opacity(0.13)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                    }
                }
        }
        .overlay {
            if let tint = account.color?.color {
                shape.strokeBorder(tint.opacity(0.55), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(shape)
        .onTapGesture(count: 2) { onEdit() }
        .contextMenu { menuItems }
        .sheet(isPresented: $isPaying) {
            PayDebtSheet(debt: account)
        }
        .sheet(isPresented: $isBorrowing) {
            BorrowSheet(debt: account)
        }
    }

    @ViewBuilder
    private var menuItems: some View {
        Button(L("Edit account"), systemImage: "pencil") { onEdit() }
        if !isFirst {
            Button(L("Move up"), systemImage: "arrow.up") { store.moveAccount(id: account.id, by: -1) }
        }
        if !isLast {
            Button(L("Move down"), systemImage: "arrow.down") { store.moveAccount(id: account.id, by: 1) }
        }
        if account.kind == .debt {
            Button(L("Borrow more…"), systemImage: "arrow.down.circle") { isBorrowing = true }
        }
        Divider()
        Button(L("Delete account…"), systemImage: "trash", role: .destructive) { onDelete() }
    }

    /// A coloured account gets a solid badge; its icon takes the window's background tone (light in light mode),
    /// as on the web, so it stays legible on bright colours in dark mode too.
    private var badge: some View {
        let tint = account.tintColor
        let isColoured = account.color != nil
        return Image(systemName: account.icon)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(isColoured ? (scheme == .dark ? Color(white: 0.1) : .white) : tint)
            .frame(width: 34, height: 34)
            .background(isColoured ? tint : tint.opacity(0.13), in: .rect(cornerRadius: 10))
    }

    private func balanceText(_ balance: Double) -> some View {
        Text(store.format(balance, in: account.currency))
            .font(.system(size: 19, weight: .semibold))
            .monospacedDigit()
            .kerning(-0.2)
            .contentTransition(.numericText())
            .foregroundStyle(balance < 0 ? FT.expense : .primary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    @ViewBuilder
    private func convertedText(_ balance: Double) -> some View {
        if account.currency != store.displayCurrency {
            Text("≈ " + store.formatInDisplay(balance, from: account.currency))
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    private func content(balance: Double) -> some View {
        // Compact, as on the web: badge + (name, balance) + menu on top, the count-in-total row underneath.
        // Every card in a row still ends on the same line (fixed minimum height, footer pushed down).
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                badge

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(account.name)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                        Text(account.currency.rawValue)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize()
                        if account.kind == .debt {
                            Text(L("Debt").uppercased())
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(FT.expense)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(FT.expense.opacity(0.15), in: .capsule)
                                .fixedSize()
                        }
                    }
                    // The converted amount sits beside the balance when it fits, otherwise on its own line —
                    // never cut off.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            balanceText(balance)
                            convertedText(balance)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            balanceText(balance)
                            convertedText(balance)
                        }
                    }
                }

                Spacer(minLength: 0)

                Menu {
                    menuItems
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(.rect)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityLabel(L("Options for {name}", ["name": account.name]))
            }

            Spacer(minLength: 0)

            HStack {
                Toggle(isOn: Binding(
                    get: { account.includeInTotal },
                    set: { newValue in
                        var updated = account
                        updated.includeInTotal = newValue
                        store.updateAccount(updated)
                    }
                )) {
                    // A constant label: the switch itself shows the state, and
                    // the control never jumps sideways under the pointer.
                    Text(L("Count in total"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .toggleStyle(.switch)
                .controlSize(.mini)

                if account.kind == .debt, balance < 0 {
                    Spacer()
                    Button(L("Pay…")) { isPaying = true }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
            }
            .frame(minHeight: 26)
        }
        .frame(minHeight: 84, alignment: .top)
    }
}

// MARK: - Shared sheet pieces

/// Required regular-account picker: no "None", or money would vanish or appear from nowhere.
private struct RegularAccountPicker: View {
    @Environment(AppStore.self) private var store
    var label: String
    @Binding var selection: UUID?
    /// Shown when there is no regular account to pick.
    var emptyHint: String

    var body: some View {
        let regular = store.accounts.filter { $0.kind == .regular }
        Picker(label, selection: $selection) {
            Text(L("Choose account…")).tag(UUID?.none)
            ForEach(regular) { account in
                Text(account.name).tag(UUID?.some(account.id))
            }
        }
        .pickerStyle(.menu)

        if regular.isEmpty {
            Text(emptyHint)
                .font(.system(size: 12))
                .foregroundStyle(FT.expense)
        }
    }
}

// MARK: - Pay debt sheet

/// Quick payment into a debt account: the same "debt payment" transfer
/// as the Expense → Debt payment flow.
private struct PayDebtSheet: View {
    @Environment(AppStore.self) private var store
    let debt: Account

    @State private var amount: Double?
    @State private var sourceAccountID: UUID?
    @State private var date = Date()

    var body: some View {
        let remaining = abs(min(0, store.balance(of: debt)))

        FTSheet(
            title: L("Pay {name}", ["name": debt.name]),
            saveTitle: L("Pay"),
            canSave: FTFormat.isValidAmount(amount) && (amount ?? 0) <= remaining + 0.005
                && store.account(sourceAccountID)?.kind == .regular,
            onSave: save
        ) {
            Section {
                HStack(spacing: 10) {
                    TextField(L("Amount"), value: $amount, format: .amount, prompt: Text("0"))
                        .monospacedDigit()
                    Text(debt.currency.rawValue)
                        .foregroundStyle(.secondary)
                }

                if let amount, FTFormat.isValidAmount(amount), amount > remaining + 0.005 {
                    Text(L("That is more than you owe."))
                        .font(.system(size: 12))
                        .foregroundStyle(FT.expense)
                }

                if remaining > 0 {
                    Button(L("Pay in full: {amount}", ["amount": store.format(remaining, in: debt.currency)])) {
                        amount = remaining
                    }
                    .buttonStyle(.link)
                    .monospacedDigit()
                }

                // The payment has to leave a real account, or the balance
                // would simply rise by the amount paid.
                RegularAccountPicker(
                    label: L("From account"),
                    selection: $sourceAccountID,
                    emptyHint: L("Add a regular account first, so the payment has somewhere to come from.")
                )

                DatePicker(L("Date"), selection: $date, displayedComponents: [.date])
            } footer: {
                Text(L("Counts as spending in your monthly stats. {amount} left on this debt.", ["amount": store.format(remaining, in: debt.currency)]))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func save() {
        guard let amount, FTFormat.isValidAmount(amount), store.account(sourceAccountID)?.kind == .regular else { return }
        // Stored titles stay in English, as on the web: saved data never depends on the interface language.
        store.addTransaction(Transaction(
            title: "\(debt.name) payment",
            amount: amount,
            currency: debt.currency,
            category: .debtPayment,
            kind: .transfer,
            date: date,
            accountID: nil,
            fromAccountID: sourceAccountID,
            toAccountID: debt.id,
            fromAccount: store.account(sourceAccountID)?.name,
            toAccount: debt.name
        ))
    }
}

// MARK: - Borrow sheet

/// Take more money out of a debt: debt account → regular account.
/// Neutral for income stats; the debt deepens by the borrowed amount.
private struct BorrowSheet: View {
    @Environment(AppStore.self) private var store
    let debt: Account

    @State private var amount: Double?
    @State private var depositAccountID: UUID?
    @State private var date = Date()

    var body: some View {
        FTSheet(
            title: L("Borrow from {name}", ["name": debt.name]),
            saveTitle: L("Borrow"),
            canSave: FTFormat.isValidAmount(amount) && store.account(depositAccountID)?.kind == .regular,
            onSave: save
        ) {
            Section {
                HStack(spacing: 10) {
                    TextField(L("Amount"), value: $amount, format: .amount, prompt: Text("0"))
                        .monospacedDigit()
                    Text(debt.currency.rawValue)
                        .foregroundStyle(.secondary)
                }

                RegularAccountPicker(
                    label: L("Deposit to"),
                    selection: $depositAccountID,
                    emptyHint: L("Add a regular account first, so the borrowed money has somewhere to land.")
                )

                DatePicker(L("Date"), selection: $date, displayedComponents: [.date])
            } footer: {
                Text(L("The debt grows by this amount and the money goes to the chosen account. It doesn't count as income."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func save() {
        guard let amount, FTFormat.isValidAmount(amount), store.account(depositAccountID)?.kind == .regular else { return }
        store.addTransaction(Transaction(
            title: "Borrowed from \(debt.name)",
            amount: amount,
            currency: debt.currency,
            category: .loanReceived,
            kind: .transfer,
            date: date,
            accountID: nil,
            fromAccountID: debt.id,
            toAccountID: depositAccountID,
            fromAccount: debt.name,
            toAccount: store.account(depositAccountID)?.name
        ))
    }
}

// MARK: - Add / Edit sheet

private struct AccountEditorSheet: View {
    @Environment(AppStore.self) private var store

    private let editing: Account?

    @State private var name: String
    @State private var icon: String
    @State private var color: AccountTint?
    @State private var currency: CurrencyCode
    @State private var kind: AccountKind
    @State private var openingBalance: Double?
    @State private var includeInTotal: Bool
    /// The currency the balance was first typed in, once a currency change has converted it.
    @State private var convertedFrom: CurrencyCode?

    init(account: Account?, defaultCurrency: CurrencyCode) {
        editing = account
        _name = State(initialValue: account?.name ?? "")
        _icon = State(initialValue: account?.icon ?? "creditcard.fill")
        _color = State(initialValue: account?.color)
        _currency = State(initialValue: account?.currency ?? defaultCurrency)
        _kind = State(initialValue: account?.kind ?? .regular)
        // Debts store a negative balance but are edited as a positive "owed";
        // regular accounts keep their sign (an overdraft stays negative).
        _openingBalance = State(initialValue: account.map { $0.kind == .debt ? abs($0.openingBalance) : $0.openingBalance })
        _includeInTotal = State(initialValue: account?.includeInTotal ?? true)
    }

    var body: some View {
        FTSheet(
            title: editing == nil ? L("New account") : L("Edit account"),
            saveTitle: editing == nil ? L("Add") : L("Save"),
            canSave: canSave,
            onSave: save
        ) {
            Section {
                TextField(L("Name"), text: $name, prompt: Text(L("e.g. Humo card")))

                if let duplicate {
                    Text(L("You already have an account named “{name}”.", ["name": duplicate.name]))
                        .font(.system(size: 12))
                        .foregroundStyle(FT.expense)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Icon"))
                    iconPicker
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Colour"))
                    ColourPicker(selection: $color)
                }
            }

            Section {
                Picker(L("Kind"), selection: $kind) {
                    ForEach(AccountKind.allCases) { kind in
                        Text(L(kind.title)).tag(kind)
                    }
                }
                .pickerStyle(.segmented)

                CurrencyPicker(label: L("Currency"), selection: $currency)
                    .onChange(of: currency) { old, new in
                        // Keep the balance meaningful: $180 becomes ~2.2M soʻm,
                        // not "180 soʻm". Linked activity is re-converted live.
                        if editing != nil, let b = openingBalance {
                            openingBalance = store.convert(b, from: old, to: new)
                            if convertedFrom == nil { convertedFrom = old }
                        }
                    }

                TextField(
                    kind == .debt ? L("Amount owed") : L("Current balance"),
                    value: $openingBalance,
                    format: .amount,
                    prompt: Text("0")
                )
                .monospacedDigit()

                if !FTFormat.isValidBalance(openingBalance) {
                    Text(L("That amount is too large."))
                        .font(.system(size: 12))
                        .foregroundStyle(FT.expense)
                } else if let convertedFrom, convertedFrom != currency {
                    Text(L("Converted from {currency} at your rates.", ["currency": convertedFrom.rawValue]))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Toggle(L("Count in total balance"), isOn: $includeInTotal)
            } footer: {
                Text(kind == .debt
                    ? L("Debts carry a negative balance and pull the total down while counted. Transfers into a debt account pay it off.")
                    : L("The balance today. Transactions linked to this account change it from here."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var iconPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 10) {
                    ForEach(Account.icons, id: \.self) { symbol in
                        Button {
                            icon = symbol
                        } label: {
                            Image(systemName: symbol)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(icon == symbol ? AnyShapeStyle(FT.accentForeground) : AnyShapeStyle(.primary))
                                .frame(width: 38, height: 38)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.pressScale)
                        .glassEffect(
                            icon == symbol
                                ? Glass.regular.tint(FT.accent).interactive()
                                : Glass.regular.interactive(),
                            in: .circle
                        )
                        .help(L(Account.iconLabel(symbol)))
                        .accessibilityLabel(L(Account.iconLabel(symbol)))
                        .accessibilityAddTraits(icon == symbol ? [.isSelected] : [])
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .animation(.snappy, value: icon)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Another account already using this name (the one being edited doesn't count).
    private var duplicate: Account? {
        guard !trimmedName.isEmpty else { return nil }
        return store.accounts.first {
            $0.id != editing?.id && $0.name.caseInsensitiveCompare(trimmedName) == .orderedSame
        }
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && duplicate == nil && FTFormat.isValidBalance(openingBalance)
    }

    private func save() {
        var account = editing ?? Account(name: trimmedName, currency: currency)
        account.name = trimmedName
        account.icon = icon
        account.color = color
        account.currency = currency
        account.kind = kind
        // Debts live below zero: "owed 2 000 000" is stored as −2 000 000.
        // Regular accounts keep the typed value (overdrafts may be negative).
        let typed = openingBalance ?? 0
        account.openingBalance = kind == .debt ? -abs(typed) : typed
        account.includeInTotal = includeInTotal
        if editing == nil {
            store.addAccount(account)
        } else {
            store.updateAccount(account)
        }
    }
}

// MARK: - Colour picker

/// "Automatic" (no colour of its own: accent, or red for debts) followed by the account colours.
/// Round swatches; the chosen one wears a ring with a small gap.
private struct ColourPicker: View {
    @Binding var selection: AccountTint?

    private static let size: CGFloat = 30

    var body: some View {
        SwatchFlow(spacing: 6) {
            swatch(
                fill: AnyShapeStyle(AngularGradient(
                    colors: [.red, .yellow, .green, .blue, .purple, .red],
                    center: .center
                )),
                ring: .secondary,
                name: L("Automatic"),
                isSelected: selection == nil
            ) { selection = nil }

            ForEach(AccountTint.allCases) { tint in
                swatch(
                    fill: AnyShapeStyle(tint.color),
                    ring: tint.color,
                    name: L(tint.title),
                    isSelected: selection == tint
                ) { selection = tint }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Colour"))
        .animation(.snappy(duration: 0.2), value: selection)
    }

    private func swatch(
        fill: AnyShapeStyle,
        ring: Color,
        name: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Circle()
                .fill(fill)
                .overlay(Circle().strokeBorder(.black.opacity(0.08), lineWidth: 1))
                .frame(width: Self.size, height: Self.size)
                // Ring: 2pt gap, then a 2pt band in the swatch's colour.
                .padding(4)
                .overlay(
                    Circle()
                        .strokeBorder(ring, lineWidth: 2)
                        .opacity(isSelected ? 1 : 0)
                )
                .contentShape(.circle)
        }
        .buttonStyle(.pressScale)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// Left-aligned rows that wrap, for the colour swatches in a narrow sheet.
private struct SwatchFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if needed > maxWidth, !row.items.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}
