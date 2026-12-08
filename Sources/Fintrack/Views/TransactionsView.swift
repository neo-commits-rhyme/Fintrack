import SwiftUI

// MARK: - Monitoring screen

/// Full transaction manager ("Monitoring"): searchable, filterable history grouped by day,
/// with add/edit sheet and confirmed deletion.
struct TransactionsView: View {
    @Environment(AppStore.self) private var store

    @State private var searchText = ""
    @State private var kindFilter: KindFilter = .all
    @State private var categoryFilter: Category? = nil

    @State private var isAddSheetPresented = false
    @State private var editingTransaction: Transaction? = nil
    @State private var pendingDeletion: Transaction? = nil

    @State private var isImportPickerPresented = false
    @State private var pendingImport: PendingStatementImport? = nil
    @State private var importError: String? = nil

    var body: some View {
        FTScreen(L("Monitoring"), subtitle: subtitle) {
            HStack(spacing: 8) {
                Button {
                    isImportPickerPresented = true
                } label: {
                    Label(L("Import…"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.glass)
                .help("\(L("Import bank statement")) (⇧⌘I)")

                Button {
                    isAddSheetPresented = true
                } label: {
                    Label(L("Add transaction"), systemImage: "plus")
                }
                .buttonStyle(.glassProminent)
                .help(L("Add transaction ({shortcut})", ["shortcut": "⌘N"]))
            }
        } content: {
            filterBar

            // The whole list crossfades as ONE unit when a filter changes:
            // no per-card shuffling. Data edits still animate in place.
            Group {
                if filteredTransactions.isEmpty {
                    GlassCard {
                        if store.transactions.isEmpty {
                            EmptyStateView(
                                icon: "list.bullet.rectangle.portrait",
                                title: L("No transactions yet"),
                                message: L("Click Add transaction (⌘N) to record your first income or expense.")
                            )
                        } else {
                            VStack(spacing: 0) {
                                EmptyStateView(
                                    icon: "magnifyingglass",
                                    title: L("No matching transactions"),
                                    message: L("Try a different search, or broaden the kind and category filters.")
                                )
                                Button(L("Clear filters")) {
                                    searchText = ""
                                    kindFilter = .all
                                    categoryFilter = nil
                                }
                                .buttonStyle(.glass)
                                // Sits under the message, inside the empty state's own bottom space.
                                .padding(.top, -26)
                                .padding(.bottom, 24)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                } else {
                    ForEach(dayGroups, id: \.day) { group in
                        VStack(alignment: .leading, spacing: FT.gridSpacing) {
                            SectionHeader(
                                FTFormat.dayLabel(group.day),
                                subtitle: dayTotalLabel(for: group.transactions)
                            )
                            GlassCard {
                                VStack(spacing: 0) {
                                    ForEach(group.transactions) { transaction in
                                        TransactionRow(
                                            transaction: transaction,
                                            onEdit: { editingTransaction = transaction },
                                            onDelete: { pendingDeletion = transaction }
                                        )
                                        if transaction.id != group.transactions.last?.id {
                                            Divider()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .id("\(kindFilter.rawValue)-\(categoryFilter?.rawValue ?? "all")")
            .transition(.blurReplace)
        }
        .animation(.smooth(duration: 0.3), value: kindFilter)
        .animation(.smooth(duration: 0.3), value: categoryFilter)
        .animation(.snappy, value: store.transactions)
        // File ▸ New Transaction (⌘N) works from every screen: it lands here
        // and opens the sheet.
        .onAppear { consumeNewTransactionRequest() }
        .onChange(of: store.newTransactionRequested) { _, _ in consumeNewTransactionRequest() }
        // File ▸ Import Bank Statement… (⇧⌘I) arrives the same way.
        .onAppear { consumeImportRequest() }
        .onChange(of: store.importStatementRequested) { _, _ in consumeImportRequest() }
        .fileImporter(isPresented: $isImportPickerPresented, allowedContentTypes: PendingStatementImport.fileTypes) { result in
            handleImportPick(result)
        }
        .sheet(item: $pendingImport) { pending in
            BankImportSheet(rows: pending.rows, accounts: store.accounts, existingImportIDs: store.existingImportIDs)
        }
        .alert(
            L("Couldn’t import this file"),
            isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            )
        ) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
        .sheet(isPresented: $isAddSheetPresented) {
            TransactionEditorSheet(transaction: nil, store: store)
        }
        .sheet(item: $editingTransaction) { transaction in
            TransactionEditorSheet(transaction: transaction, store: store)
        }
        .transactionDeleteConfirmation($pendingDeletion)
    }

    // MARK: Filter bar

    private var filterBar: some View {
        GlassCard(cornerRadius: FT.smallRadius, padding: 10) {
            HStack(spacing: 14) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField(L("Search transactions"), text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .onExitCommand { searchText = "" }
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help(L("Clear search"))
                        .accessibilityLabel(L("Clear search"))
                    }
                }
                .frame(maxWidth: .infinity)

                GlassSegmentedPicker(
                    options: KindFilter.allCases,
                    title: { L($0.title) },
                    selection: $kindFilter
                )
                .fixedSize()
                .accessibilityLabel(L("Kind"))

                Menu {
                    Picker(L("Category"), selection: $categoryFilter) {
                        Text(L("All categories")).tag(Category?.none)
                        ForEach(Category.allCases) { category in
                            Label(category.label, systemImage: category.icon)
                                .tag(Category?.some(category))
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    Label(
                        categoryFilter?.label ?? L("All categories"),
                        systemImage: categoryFilter?.icon ?? "line.3.horizontal.decrease.circle"
                    )
                }
                .fixedSize()
                .help(L("Filter by category"))
            }
        }
    }

    // MARK: Derived data

    private var subtitle: String {
        let count = store.transactions.count
        let net = store.monthIncome - store.monthExpense
        let netLabel = "\(net > 0 ? "+" : "")\(store.format(net, in: store.displayCurrency))"
        return "\(L("{n} transaction|{n} transactions", ["n": count])) · \(L("{amount} net this month", ["amount": netLabel]))"
    }

    private var filteredTransactions: [Transaction] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.transactions.filter { transaction in
            if !kindFilter.matches(transaction) { return false }
            if let category = categoryFilter, transaction.category != category { return false }
            guard !query.isEmpty else { return true }
            return transaction.title.localizedCaseInsensitiveContains(query)
                || transaction.note.localizedCaseInsensitiveContains(query)
                || transaction.category.label.localizedCaseInsensitiveContains(query)
                || transaction.category.title.localizedCaseInsensitiveContains(query)
        }
    }

    /// Filtered transactions bucketed by calendar day, newest day first.
    /// Store order (newest first) is preserved inside each bucket.
    private var dayGroups: [(day: Date, transactions: [Transaction])] {
        let grouped = Dictionary(grouping: filteredTransactions) { $0.date.startOfDay }
        return grouped.keys.sorted(by: >).map { (day: $0, transactions: grouped[$0] ?? []) }
    }

    private func dayTotalLabel(for transactions: [Transaction]) -> String {
        // Debt payments are net-worth neutral but the user counts them as
        // money out for the day.
        let total = transactions.reduce(0.0) { sum, t in
            let flow = t.isDebtPayment ? -t.amount : t.signedAmount
            return sum + store.inDisplay(flow, from: t.currency)
        }
        let formatted = store.format(total, in: store.displayCurrency)
        return total > 0 ? "+\(formatted)" : formatted
    }

    private func consumeNewTransactionRequest() {
        guard store.newTransactionRequested else { return }
        store.newTransactionRequested = false
        editingTransaction = nil
        isAddSheetPresented = true
    }

    private func consumeImportRequest() {
        guard store.importStatementRequested else { return }
        store.importStatementRequested = false
        isImportPickerPresented = true
    }

    private func handleImportPick(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            pendingImport = PendingStatementImport(rows: try BankImport.readStatement(at: url))
        } catch CocoaError.userCancelled {
            // Closing the picker isn't a failure.
        } catch {
            importError = error.localizedDescription
        }
    }
}

// MARK: - Delete confirmation

private extension View {
    /// "Delete transaction?" with the amount and day, shared by the list (context menu) and the edit sheet.
    func transactionDeleteConfirmation(_ pending: Binding<Transaction?>, onDeleted: @escaping () -> Void = {}) -> some View {
        modifier(TransactionDeleteConfirmation(pending: pending, onDeleted: onDeleted))
    }
}

private struct TransactionDeleteConfirmation: ViewModifier {
    @Environment(AppStore.self) private var store
    @Binding var pending: Transaction?
    var onDeleted: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            L("Delete transaction?"),
            isPresented: Binding(
                get: { pending != nil },
                set: { if !$0 { pending = nil } }
            ),
            titleVisibility: .visible,
            presenting: pending
        ) { transaction in
            Button(L("Delete “{name}”", ["name": transaction.displayTitle]), role: .destructive) {
                store.deleteTransaction(id: transaction.id)
                onDeleted()
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: { transaction in
            Text(L("{amount} from {day} will be removed. This cannot be undone.", [
                "amount": store.format(transaction.amount, in: transaction.currency),
                "day": Self.relativeDay(FTFormat.dayLabel(transaction.date)),
            ]))
        }
    }

    /// "Today"/"Yesterday" read mid-sentence in lower case; dates stay as they are.
    private static func relativeDay(_ label: String) -> String {
        label == L("Today") || label == L("Yesterday") ? label.lowercased() : label
    }
}

// MARK: - Kind filter

private enum KindFilter: String, CaseIterable, Identifiable {
    case all
    case income
    case expense
    case transfers

    var id: String { rawValue }

    /// English; shown through `L()`.
    var title: String {
        switch self {
        case .all: "All"
        case .income: "Income"
        case .expense: "Expense"
        case .transfers: "Transfers"
        }
    }

    /// Debt payments live under BOTH Expense (they're spending to the user)
    /// and Transfers (that's their ledger form).
    func matches(_ transaction: Transaction) -> Bool {
        switch self {
        case .all: true
        case .income: transaction.kind == .income || transaction.isLoanReceived
        case .expense: transaction.isSpending
        case .transfers: transaction.kind == .transfer
        }
    }
}

// MARK: - Row

private struct TransactionRow: View {
    @Environment(AppStore.self) private var store
    var transaction: Transaction
    var onEdit: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CategoryBadge(category: transaction.category)

            VStack(alignment: .leading, spacing: 2) {
                Text(transaction.displayTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                if !detailText.isEmpty {
                    Text(detailText)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 16)

            VStack(alignment: .trailing, spacing: 2) {
                Text(store.signedDisplayAmount(transaction))
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(transaction.kind == .income ? FT.income : .primary)
                if transaction.currency != store.displayCurrency {
                    Text(store.format(transaction.amount, in: transaction.currency))
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 9)
        .contentShape(.rect)
        .onTapGesture(count: 2) { onEdit() }
        .contextMenu {
            Button {
                onEdit()
            } label: {
                Label(L("Edit"), systemImage: "pencil")
            }
            Button(role: .destructive) {
                onDelete()
            } label: {
                Label(L("Delete"), systemImage: "trash")
            }
        }
    }

    private var detailText: String {
        var parts: [String] = []
        if transaction.kind == .transfer {
            let from = store.account(transaction.fromAccountID)?.name
                ?? transaction.fromAccount ?? L("Unlinked")
            let to = store.account(transaction.toAccountID)?.name
                ?? transaction.toAccount ?? L("Unlinked")
            var base = "\(from) → \(to)"
            if let received = transaction.toAmount, let currency = transaction.toCurrency {
                base += " · \(L("received {amount}", ["amount": store.format(received, in: currency)]))"
            }
            parts.append(base)
        } else {
            // A transaction saved without a note is titled after its category; don't say it twice.
            if transaction.title != transaction.category.title {
                parts.append(transaction.category.label)
            }
            if let account = store.account(transaction.accountID) {
                parts.append(account.name)
            }
        }
        if !transaction.note.isEmpty { parts.append(transaction.note) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Add / Edit sheet

/// New and edited transactions. Field order follows the web app: Amount (focused) with its currency, Kind,
/// Category (or From/To for a transfer), Account, Date, Note.
private struct TransactionEditorSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private let editing: Transaction?
    /// The day is picked; the time of day comes from the original entry, or from the moment the sheet opened.
    /// State, so a re-created view keeps the moment it first opened.
    @State private var timeSource: Date
    /// Older and imported entries can carry extra details; keep them editable rather than hidden.
    private let showsDetails: Bool

    /// The Note field, which doubles as the title. Untitled entries are stored under their category's
    /// English name, so that reads back as "no note".
    @State private var title: String
    @State private var amount: Double?
    @State private var currency: CurrencyCode
    @State private var kind: TransactionKind
    @State private var category: Category
    @State private var day: Date
    /// Legacy free-text details (the stored `note`), shown only when an entry already has some.
    @State private var details: String
    @State private var accountID: UUID?
    @State private var fromAccountID: UUID?
    @State private var toAccountID: UUID?
    @State private var debtAccountID: UUID?
    @State private var newFromName = ""
    @State private var newToName = ""
    @State private var newDebtName = ""
    /// Cross-currency transfer: what lands on the destination, in its currency.
    @State private var receivedAmount: Double?
    @State private var receivedEdited: Bool
    /// Editing a debt payment or loan whose debt was deleted: say so until the user picks something else.
    @State private var staleDebt: Bool
    @State private var pendingDeletion: Transaction? = nil
    @FocusState private var amountFocused: Bool

    /// Sentinel key for the "New account…" / "New debt…" escape hatches.
    private static let newAccountSentinel = UUID(uuidString: "00000000-0000-0000-0000-0000FFFF0001")!

    init(transaction: Transaction?, store: AppStore) {
        editing = transaction
        let accounts = store.accounts
        func existing(_ id: UUID?) -> UUID? {
            guard let id, accounts.contains(where: { $0.id == id }) else { return nil }
            return id
        }
        // A stale or no-longer-debt link starts empty, so the user must pick a real debt.
        func debt(_ id: UUID?) -> UUID? {
            guard let id, accounts.contains(where: { $0.id == id && $0.kind == .debt }) else { return nil }
            return id
        }

        let source = transaction?.date ?? Date()
        _timeSource = State(initialValue: source)
        showsDetails = !(transaction?.note.isEmpty ?? true)
        _day = State(initialValue: source.startOfDay)
        _title = State(initialValue: transaction.map { $0.title == $0.category.title ? "" : $0.title } ?? "")
        _amount = State(initialValue: transaction?.amount)
        _details = State(initialValue: transaction?.note ?? "")
        _receivedAmount = State(initialValue: transaction?.toAmount)
        _receivedEdited = State(initialValue: transaction?.toAmount != nil)

        var kind = TransactionKind.expense
        var category = Category.groceries
        var accountID: UUID? = nil
        var fromID: UUID? = nil
        var toID: UUID? = nil
        var debtID: UUID? = nil
        if let transaction, transaction.isDebtPayment {
            // Debt payments re-open in the expense form they were created from.
            kind = .expense
            category = .debtPayment
            accountID = existing(transaction.fromAccountID)
            debtID = debt(transaction.toAccountID)
        } else if let transaction, transaction.isLoanReceived {
            // Borrowings re-open in the income form they were created from.
            kind = .income
            category = .loanReceived
            accountID = existing(transaction.toAccountID)
            debtID = debt(transaction.fromAccountID)
        } else if let transaction {
            kind = transaction.kind
            category = transaction.category
            accountID = existing(transaction.accountID)
            fromID = existing(transaction.fromAccountID)
            toID = existing(transaction.toAccountID)
        } else {
            // A new entry starts on the user's most-used expense category, and on the regular account used
            // most, so money comes from somewhere unless the user says otherwise.
            let hasDebts = accounts.contains { $0.kind == .debt }
            category = Ranking.frequentCategories(
                store.transactions, kind: .expense, allowed: Self.categories(for: .expense, hasDebts: hasDebts), limit: 1
            ).first ?? .groceries
            accountID = Ranking.frequentAccounts(store.transactions, ids: accounts.filter { $0.kind == .regular }.map(\.id)).first
        }
        _kind = State(initialValue: kind)
        _category = State(initialValue: category)
        _accountID = State(initialValue: accountID)
        _fromAccountID = State(initialValue: fromID)
        _toAccountID = State(initialValue: toID)
        _debtAccountID = State(initialValue: debtID)
        _staleDebt = State(initialValue: transaction.map { ($0.isDebtPayment || $0.isLoanReceived) && debtID == nil } ?? false)
        // A new entry is typed in its account's currency.
        _currency = State(initialValue: transaction?.currency
            ?? accounts.first { $0.id == accountID }?.currency
            ?? store.displayCurrency)
    }

    /// The categories a form kind offers. "Debt payment" only makes sense once a debt account exists.
    private static func categories(for kind: TransactionKind, hasDebts: Bool) -> [Category] {
        var list = kind == .income ? Category.incomeCategories : Category.expenseCategories
        if !hasDebts { list.removeAll { $0 == .debtPayment } }
        return list
    }

    // MARK: Body

    var body: some View {
        FTSheet(
            title: editing == nil ? L("New transaction") : L("Edit transaction"),
            saveTitle: editing == nil ? L("Add") : L("Save"),
            canSave: canSave,
            onSave: save
        ) {
            HStack(spacing: 10) {
                TextField(L("Amount"), value: $amount, format: .amount, prompt: Text("0"))
                    .monospacedDigit()
                    .focused($amountFocused)
                CurrencyPicker(label: L("Currency"), selection: $currency)
                    .labelsHidden()
                    .fixedSize()
            }
            if let amountError {
                errorText(amountError)
            }

            field(L("Kind")) {
                KindSegmentedPicker(selection: kind, onChange: changeKind)
            }

            if kind == .transfer {
                transferRows
            } else {
                categoryAndAccountRows
            }

            field(L("Date")) {
                DayPicker(label: L("Date"), day: $day)
            }

            TextField(L("Note"), text: $title, prompt: Text(L("Optional")))

            if showsDetails {
                TextField(L("Details"), text: $details, prompt: Text(L("Optional")))
            }

            if let editing {
                Section {
                    Button(role: .destructive) {
                        pendingDeletion = editing
                    } label: {
                        Label(L("Delete transaction"), systemImage: "trash")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(FT.expense)
                }
            }
        }
        .frame(minWidth: 500, idealWidth: 540, maxWidth: 720, minHeight: 520, idealHeight: 680, maxHeight: 1000)
        .transactionDeleteConfirmation($pendingDeletion) { dismiss() }
        // Amount first: the sheet opens ready to type it.
        .onAppear { DispatchQueue.main.async { amountFocused = true } }
    }

    // MARK: Transfer

    @ViewBuilder
    private var transferRows: some View {
        endpointPicker(
            label: L("From account"), nameLabel: L("From account name"),
            selection: fromAccountID, onPick: pickFrom, newName: $newFromName,
            ranked: rankedFrom, exclude: nil, error: nil, showsSwap: false
        )
        endpointPicker(
            label: L("To account"), nameLabel: L("To account name"),
            selection: toAccountID, onPick: { toAccountID = $0 }, newName: $newToName,
            ranked: rankedTo,
            // The destination list hides the source, so both ends can't be the same account.
            exclude: fromAccountID == Self.newAccountSentinel ? nil : fromAccountID,
            error: sameEndpoints ? L("Choose two different accounts.") : nil,
            showsSwap: true
        )
        if let destination = crossCurrencyDestination {
            // Fix what arrived, so a later rate edit never re-prices it.
            HStack(spacing: 10) {
                TextField(L("Amount received"), value: Binding(
                    get: { receivedEdited ? receivedAmount : suggestedReceived },
                    set: { receivedAmount = $0; receivedEdited = true }
                ), format: .amount, prompt: Text("0"))
                    .monospacedDigit()
                Text(destination.currency.rawValue)
                    .foregroundStyle(.secondary)
            }
            if let receivedError {
                errorText(receivedError)
            }
            Text(L("{account} is in {currency}. At your current rate that’s {amount}; edit it to what the bank actually credited.", [
                "account": destination.name,
                "currency": destination.currency.rawValue,
                "amount": store.format(suggestedReceived, in: destination.currency),
            ]))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    /// A transfer end: the account buttons (most used first, More for the rest, "New account…" among them),
    /// which reveals a name field. `exclude` hides the other end's account.
    @ViewBuilder
    private func endpointPicker(
        label: String,
        nameLabel: String,
        selection: UUID?,
        onPick: @escaping (UUID?) -> Void,
        newName: Binding<String>,
        ranked: [UUID],
        exclude: UUID?,
        error: String?,
        showsSwap: Bool
    ) -> some View {
        let isNew = selection == Self.newAccountSentinel
        let choices = store.accounts.filter { $0.id != exclude }.map(accountChoice)
            + [AccountChoice(key: Self.newAccountSentinel, title: L("New account…"), detail: nil, icon: "plus", tint: .gray)]
        field(label) {
            AccountButtonsPicker(
                label: label, choices: choices, ranked: ranked, selection: selection,
                invalid: !isNew && error != nil, onChange: onPick
            )
            if !isNew, let error {
                errorText(error)
            }
        } accessory: {
            if showsSwap {
                // Between the two ends, on the To header: swaps both, typed new-account names included.
                Button(action: swapEnds) {
                    Label(L("Swap"), systemImage: "arrow.up.arrow.down")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .disabled(fromAccountID == nil && toAccountID == nil)
            }
        }
        if isNew {
            TextField(nameLabel, text: newName, prompt: Text(L("e.g. Kapital Visa")))
            if let error {
                errorText(error)
            }
        }
    }

    // MARK: Income / expense

    @ViewBuilder
    private var categoryAndAccountRows: some View {
        field(L("Category")) {
            CategoryTilesPicker(
                label: L("Category"), top: topCategories, all: availableCategories, selection: category,
                tone: kind == .income ? FT.income : FT.expense, onChange: changeCategory
            )
            // Another kind is another list: it opens collapsed.
            .id(kind)
        }

        if isDebtPaymentEntry {
            Picker(L("Pay toward"), selection: $debtAccountID) {
                Text(L("Choose debt…")).tag(UUID?.none)
                ForEach(debtAccounts) { debt in
                    Text(L("{name}, {amount} left", [
                        "name": debt.name,
                        "amount": store.format(abs(store.balance(of: debt)), in: debt.currency),
                    ]))
                    .tag(UUID?.some(debt.id))
                }
            }
            .pickerStyle(.menu)

            if let debtError {
                errorText(debtError)
            }

            if let debt = selectedDebt {
                let remaining = abs(min(0, store.balance(of: debt)))
                if remaining > 0 {
                    Button(L("Pay in full: {amount}", ["amount": store.format(remaining, in: debt.currency)])) {
                        amount = remaining
                        currency = debt.currency
                    }
                    .buttonStyle(.link)
                }
            }
        }

        if isLoanEntry {
            Picker(L("From debt"), selection: $debtAccountID) {
                Text(L("Choose debt…")).tag(UUID?.none)
                ForEach(debtAccounts) { debt in
                    Text(L("{name}, owes {amount}", [
                        "name": debt.name,
                        "amount": store.format(abs(min(0, store.balance(of: debt))), in: debt.currency),
                    ]))
                    .tag(UUID?.some(debt.id))
                }
                Divider()
                Label(L("New debt…"), systemImage: "plus").tag(UUID?.some(Self.newAccountSentinel))
            }
            .pickerStyle(.menu)

            if debtAccountID == Self.newAccountSentinel {
                TextField(L("Debt name"), text: $newDebtName, prompt: Text(L("e.g. Bank loan")))
            }
            if let debtError {
                errorText(debtError)
            }
        }

        if !store.accounts.isEmpty || requiresAccount {
            field(accountRowLabel) {
                // Debt payments and loans must move real money, so they offer no "No account".
                if !accountChoices.isEmpty {
                    AccountButtonsPicker(
                        label: accountRowLabel, choices: accountChoices, ranked: rankedAccounts, selection: accountID,
                        invalid: accountError != nil, onChange: pickAccount
                    )
                }
                if let accountError {
                    errorText(accountError)
                }
            }
        }
    }

    // MARK: Layout helpers

    /// A labelled row with its control under the label: the grids need the sheet's full width.
    private func field<Content: View, Accessory: View>(
        _ label: String,
        @ViewBuilder content: () -> Content,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                Spacer(minLength: 8)
                accessory()
            }
            content()
        }
        .padding(.vertical, 2)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        field(label, content: content, accessory: { EmptyView() })
    }

    private func errorText(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 12))
            .foregroundStyle(FT.expense)
    }

    private func accountChoice(_ account: Account) -> AccountChoice {
        AccountChoice(
            key: account.id,
            title: account.name,
            detail: FTFormat.compactMoney(store.balance(of: account), currency: account.currency),
            icon: account.icon,
            tint: account.tintColor
        )
    }

    // MARK: Choices

    private var regularAccounts: [Account] { store.accounts.filter { $0.kind == .regular } }

    private var debtAccounts: [Account] { store.accounts.filter { $0.kind == .debt } }

    private var availableCategories: [Category] {
        var list = Self.categories(for: kind, hasDebts: !debtAccounts.isEmpty)
        // Keep "Debt payment" listed when this entry already is one (its debt was deleted), so the grid
        // never loses the current choice.
        if category == .debtPayment && !list.contains(.debtPayment) && kind == .expense {
            list = Category.expenseCategories
        }
        return list
    }

    /// The five the user picks most often come first; the rest sit behind "More".
    private var topCategories: [Category] {
        Ranking.frequentCategories(store.transactions, kind: kind, allowed: availableCategories, limit: 5)
    }

    /// Regular accounts, plus an existing non-regular link so it isn't silently dropped.
    private var accountOptions: [Account] {
        var list = regularAccounts
        if let current = store.account(accountID), current.kind != .regular, !requiresAccount {
            list.append(current)
        }
        return list
    }

    /// Most used first, each with its balance; "No account" last where it's allowed.
    private var accountChoices: [AccountChoice] {
        accountOptions.map(accountChoice)
            + (requiresAccount ? [] : [AccountChoice(key: nil, title: L("No account"), detail: nil, icon: "xmark", tint: .gray)])
    }

    private var rankedAccounts: [UUID] {
        Ranking.frequentAccounts(store.transactions, ids: accountOptions.map(\.id))
    }

    /// Only plain transfers count toward where transfers start and land: loans and debt payments also have
    /// two ends, but they aren't moves between the user's own accounts.
    private var plainTransfers: [Transaction] {
        store.transactions.filter { $0.kind == .transfer && $0.category == .transfer }
    }

    /// Accounts never used as an end fill in regular-first, so a debt doesn't take a top spot by sorting first.
    private var endOrder: [UUID] {
        (regularAccounts + store.accounts.filter { $0.kind != .regular }).map(\.id)
    }

    private var rankedFrom: [UUID] { Ranking.frequentAccounts(plainTransfers, ids: endOrder, roles: [.from]) }
    private var rankedTo: [UUID] { Ranking.frequentAccounts(plainTransfers, ids: endOrder, roles: [.to]) }

    // MARK: Changes

    private func changeKind(_ next: TransactionKind) {
        let previous = kind
        kind = next
        if next == .transfer {
            category = .transfer
            // A new transfer starts from the account money usually leaves.
            if editing == nil, fromAccountID == nil, let first = rankedFrom.first { pickFrom(first) }
        } else if next != previous {
            let list = Self.categories(for: next, hasDebts: !debtAccounts.isEmpty)
            if !list.contains(category) {
                category = Ranking.frequentCategories(store.transactions, kind: next, allowed: list, limit: 1).first
                    ?? list.first ?? .other
            }
        }
        // The debt picker belongs to one flow; never carry a "New debt…" placeholder from the loan form
        // into the payment form.
        debtAccountID = nil
        newDebtName = ""
        staleDebt = false
    }

    private func changeCategory(_ next: Category) {
        category = next
        debtAccountID = nil
        newDebtName = ""
        staleDebt = false
    }

    /// A new entry is usually typed in the chosen account's currency.
    private func pickAccount(_ id: UUID?) {
        accountID = id
        if editing == nil, let account = store.account(id) { currency = account.currency }
    }

    private func pickFrom(_ id: UUID?) {
        fromAccountID = id
        // The destination list hides the source, so a destination equal to the new source is cleared.
        if let id, id != Self.newAccountSentinel, id == toAccountID { toAccountID = nil }
        // A transfer is usually typed in the source account's currency.
        if editing == nil, let source = store.account(id) { currency = source.currency }
    }

    private func swapEnds() {
        let (from, to, fromName, toName) = (fromAccountID, toAccountID, newFromName, newToName)
        fromAccountID = to
        toAccountID = from
        newFromName = toName
        newToName = fromName
        if editing == nil, let source = store.account(to) { currency = source.currency }
    }

    // MARK: Transfer endpoints

    /// The final endpoint names, used for validation only.
    private func endpointName(selection: UUID?, typed: String) -> String {
        if selection == Self.newAccountSentinel {
            return typed.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return store.account(selection)?.name ?? ""
    }

    private var resolvedFrom: String { endpointName(selection: fromAccountID, typed: newFromName) }
    private var resolvedTo: String { endpointName(selection: toAccountID, typed: newToName) }

    private var sameEndpoints: Bool {
        !resolvedFrom.isEmpty && resolvedFrom.caseInsensitiveCompare(resolvedTo) == .orderedSame
    }

    /// The destination account when it holds a different currency than the
    /// amount typed; only then does "Amount received" need asking.
    private var crossCurrencyDestination: Account? {
        guard kind == .transfer, let destination = store.account(toAccountID), destination.currency != currency else { return nil }
        return destination
    }

    private var suggestedReceived: Double {
        guard let destination = crossCurrencyDestination else { return 0 }
        return store.convert(amount ?? 0, from: currency, to: destination.currency)
    }

    // MARK: Validation

    /// Debt payments need a source account; loans need a deposit account.
    private var requiresAccount: Bool { isDebtPaymentEntry || isLoanEntry }

    /// The chosen debt, only when it really is a debt account (never the
    /// "New debt…" placeholder, never a regular account).
    private var selectedDebt: Account? {
        guard let debt = store.account(debtAccountID), debt.kind == .debt else { return nil }
        return debt
    }

    private var trimmedNewDebtName: String {
        newDebtName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A new debt can't take the name of an account that isn't a debt (the same name reuses that debt).
    private var newDebtClash: Account? {
        guard debtAccountID == Self.newAccountSentinel, !trimmedNewDebtName.isEmpty else { return nil }
        return store.accounts.first { $0.kind != .debt && $0.name.caseInsensitiveCompare(trimmedNewDebtName) == .orderedSame }
    }

    /// Expense form with the "Debt payment" category selected.
    private var isDebtPaymentEntry: Bool { kind == .expense && category == .debtPayment }

    /// Income form with the "Loan received" category selected.
    private var isLoanEntry: Bool { kind == .income && category == .loanReceived }

    private var accountRowLabel: String {
        if isDebtPaymentEntry { return L("From account") }
        if isLoanEntry { return L("Deposit to") }
        return L("Account")
    }

    private var amountError: String? {
        guard let amount else { return nil }
        if !amount.isFinite || amount <= 0 { return L("Enter an amount greater than zero.") }
        if amount >= FTFormat.maxAmount { return L("That amount is too large.") }
        return nil
    }

    private var receivedError: String? {
        guard crossCurrencyDestination != nil, receivedEdited, !FTFormat.isValidAmount(receivedAmount) else { return nil }
        return L("Enter the amount that arrived, above 0.")
    }

    private var debtError: String? {
        if let clash = newDebtClash { return L("You already have an account named “{name}”.", ["name": clash.name]) }
        if isDebtPaymentEntry && debtAccounts.isEmpty { return L("No debt accounts left. Choose another category.") }
        if staleDebt && requiresAccount && debtAccountID == nil {
            return L("The debt this was linked to no longer exists. Choose another, or change the category.")
        }
        return nil
    }

    private var accountError: String? {
        requiresAccount && regularAccounts.isEmpty ? L("Add a regular account in Accounts first.") : nil
    }

    private var canSave: Bool {
        guard FTFormat.isValidAmount(amount) else { return false }
        if kind == .transfer {
            if receivedError != nil { return false }
            return !resolvedFrom.isEmpty && !resolvedTo.isEmpty && !sameEndpoints
        }
        // A real source/destination account, otherwise the money would leave nowhere.
        if requiresAccount && store.account(accountID)?.kind != .regular { return false }
        if isDebtPaymentEntry { return selectedDebt != nil }
        if isLoanEntry {
            if debtAccountID == Self.newAccountSentinel {
                return !trimmedNewDebtName.isEmpty && newDebtClash == nil
            }
            return selectedDebt != nil
        }
        return true
    }

    // MARK: Save

    /// The picked day at the original time of day; an untouched day keeps the original timestamp exactly.
    private var storedDate: Date {
        if let editing, day.isSameDay(as: timeSource) { return editing.date }
        let calendar = Calendar.current
        var parts = calendar.dateComponents([.year, .month, .day], from: day)
        let time = calendar.dateComponents([.hour, .minute, .second], from: timeSource)
        parts.hour = time.hour
        parts.minute = time.minute
        parts.second = time.second
        return calendar.date(from: parts) ?? day
    }

    private func save() {
        guard let amount, FTFormat.isValidAmount(amount) else { return }

        var fromID = fromAccountID
        var toID = toAccountID
        var storedKind = kind
        var storedCategory = kind == .transfer ? Category.transfer : category

        if kind == .transfer {
            if fromID == Self.newAccountSentinel {
                fromID = store.createAccount(named: newFromName, currency: currency).id
            }
            if toID == Self.newAccountSentinel {
                toID = store.createAccount(named: newToName, currency: currency).id
            }
        } else if isDebtPaymentEntry {
            // A debt payment is a transfer under the hood: source account →
            // debt account. Stats still count it as spending.
            storedKind = .transfer
            storedCategory = .debtPayment
            fromID = accountID
            toID = selectedDebt?.id
        } else if isLoanEntry {
            // Borrowing: debt account → deposit account. The debt deepens,
            // the card grows, net worth stays honest. Income stats untouched.
            storedKind = .transfer
            storedCategory = .loanReceived
            var debtID = selectedDebt?.id
            if debtAccountID == Self.newAccountSentinel {
                debtID = store.createAccount(named: newDebtName, currency: currency, kind: .debt).id
            }
            fromID = debtID
            toID = accountID
        }

        let isTransferForm = storedKind == .transfer

        // Received amount only for cross-currency transfers; nil otherwise so
        // same-currency moves stay exact.
        var storedToAmount: Double? = nil
        var storedToCurrency: CurrencyCode? = nil
        if let destination = crossCurrencyDestination {
            storedToAmount = receivedEdited ? receivedAmount : suggestedReceived
            storedToCurrency = destination.currency
        }

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let transaction = Transaction(
            id: editing?.id ?? UUID(),
            // No note: the category's English name, so stored data never depends on the interface language.
            title: trimmedTitle.isEmpty ? storedCategory.title : trimmedTitle,
            amount: amount,
            currency: currency,
            category: storedCategory,
            kind: storedKind,
            date: storedDate,
            note: details.trimmingCharacters(in: .whitespacesAndNewlines),
            accountID: isTransferForm ? nil : accountID,
            fromAccountID: isTransferForm ? fromID : nil,
            toAccountID: isTransferForm ? toID : nil,
            // Names duplicated for JSON readability + pre-account file compat.
            fromAccount: isTransferForm ? store.account(fromID)?.name : nil,
            toAccount: isTransferForm ? store.account(toID)?.name : nil,
            toAmount: storedToAmount,
            toCurrency: storedToCurrency,
            // Edits must not make a re-import bring the row back as new.
            importID: editing?.importID
        )
        if editing == nil {
            store.addTransaction(transaction)
        } else {
            store.updateTransaction(transaction)
        }
    }
}
