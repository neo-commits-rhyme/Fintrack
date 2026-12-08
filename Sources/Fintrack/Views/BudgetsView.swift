import SwiftUI

// MARK: - Budgets screen

/// Monthly category budgets: an overall summary, a grid of per-category cards,
/// and an add/edit sheet. All per-budget math comes from `store.status(of:)`,
/// so amounts on each card are in that budget's own currency; the summary
/// converts everything into the display currency.
struct BudgetsView: View {
    @Environment(AppStore.self) private var store

    @State private var isAddingBudget = false
    @State private var editingBudget: Budget?

    /// "December 2026": the month in the interface language, then the year.
    private var subtitle: String {
        let now = Date()
        return "\(L10n.monthTitle(of: now)) \(Calendar.current.component(.year, from: now))"
    }

    var body: some View {
        FTScreen(L("Budgets"), subtitle: subtitle) {
            // Neutral, as on the web: the filled accent is kept for the one
            // action inside a sheet or an empty state.
            Button {
                isAddingBudget = true
            } label: {
                Label(L("New budget"), systemImage: "plus")
            }
            .buttonStyle(.glass)
            .disabled(store.unbudgetedCategories.isEmpty)
            .help(store.unbudgetedCategories.isEmpty
                ? L("Every expense category already has a budget")
                : L("Set a monthly limit for a category"))
        } content: {
            if store.budgets.isEmpty {
                emptyState
            } else {
                summaryCard

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 300), spacing: FT.gridSpacing, alignment: .top)],
                    spacing: FT.gridSpacing
                ) {
                    ForEach(store.budgets) { budget in
                        BudgetCard(budget: budget) {
                            editingBudget = budget
                        }
                    }
                }
                .animation(.snappy, value: store.budgets)
            }
        }
        .sheet(isPresented: $isAddingBudget) {
            BudgetEditorSheet(
                budget: nil,
                categories: store.unbudgetedCategories,
                defaultCurrency: store.displayCurrency
            )
        }
        .sheet(item: $editingBudget) { budget in
            BudgetEditorSheet(
                budget: budget,
                categories: editableCategories(for: budget),
                defaultCurrency: budget.currency
            )
        }
    }

    /// When editing, the picker offers the budget's current category plus any
    /// category that doesn't have a budget yet, in the canonical expense order.
    private func editableCategories(for budget: Budget) -> [Category] {
        let allowed = Set(store.unbudgetedCategories).union([budget.category])
        return Category.expenseCategories.filter { allowed.contains($0) }
    }

    // MARK: Summary

    private var summaryCard: some View {
        let display = store.displayCurrency
        let totalBudgeted = store.budgets.reduce(0) { sum, budget in
            sum + store.inDisplay(budget.limit, from: budget.currency)
        }
        let totalSpent = store.budgets.reduce(0) { sum, budget in
            sum + store.inDisplay(store.status(of: budget).spent, from: budget.currency)
        }
        let overCount = store.budgets.count { store.status(of: $0).isOver }
        let fraction = totalBudgeted > 0 ? totalSpent / totalBudgeted : 0
        // Sum per-budget remainders so an overspent category can't "donate"
        // its deficit to categories that still have room.
        let totalLeft = store.budgets.reduce(0) { sum, budget in
            sum + store.inDisplay(store.status(of: budget).remaining, from: budget.currency)
        }

        return GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(L("Spent this month"))
                        .font(FT.captionFont)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if overCount > 0 {
                        Text(L("{n} over budget", ["n": overCount]))
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(FT.expense)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(FT.expense.opacity(0.14), in: .capsule)
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(store.format(totalSpent, in: display))
                        .font(.system(size: 28, weight: .semibold))
                        .monospacedDigit()
                        .kerning(-0.3)
                        .contentTransition(.numericText())
                    Text(L("of {amount} budgeted", ["amount": store.format(totalBudgeted, in: display)]))
                        .font(FT.captionFont)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)

                GlassProgressBar(fraction: fraction, tint: FT.accent)
                    .accessibilityElement()
                    .accessibilityLabel(L("Spent of total monthly budget"))
                    .accessibilityValue("\(Int((fraction * 100).rounded()))%")

                Group {
                    if totalSpent > totalBudgeted {
                        Text(L("{amount} over the monthly plan", ["amount": store.format(totalSpent - totalBudgeted, in: display)]))
                            .fontWeight(.semibold)
                            .foregroundStyle(FT.expense)
                    } else {
                        Text(L("{amount} left to spend this month", ["amount": store.format(totalLeft, in: display)]))
                            .foregroundStyle(.secondary)
                    }
                }
                .font(FT.captionFont)
                .monospacedDigit()
            }
        }
        .animation(.snappy, value: totalSpent)
    }

    // MARK: Empty state

    private var emptyState: some View {
        GlassCard {
            VStack(spacing: 0) {
                EmptyStateView(
                    icon: "chart.pie",
                    title: L("No budgets yet"),
                    message: L("Pick a category and set a monthly limit. Fintrack counts every expense against it and starts over on the 1st.")
                )
                Button {
                    isAddingBudget = true
                } label: {
                    Label(L("Create a budget"), systemImage: "plus")
                }
                .buttonStyle(.glassProminent)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 12)
        }
    }
}

// MARK: - Budget card

private struct BudgetCard: View {
    @Environment(AppStore.self) private var store
    var budget: Budget
    var onEdit: () -> Void

    @State private var isConfirmingDelete = false

    var body: some View {
        let status = store.status(of: budget)
        let name = budget.category.label

        GlassCard(tint: status.isOver ? FT.expense : nil) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    CategoryBadge(category: budget.category)
                    Text(name)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                    Spacer()
                    Menu {
                        Button(L("Edit budget"), systemImage: "pencil") {
                            onEdit()
                        }
                        Button(L("Delete budget"), systemImage: "trash", role: .destructive) {
                            isConfirmingDelete = true
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .help(L("Options for {category}", ["category": name]))
                    .accessibilityLabel(L("Options for {category}", ["category": name]))
                }

                Text(store.format(status.spent, in: budget.currency))
                    .font(.system(size: 24, weight: .semibold))
                    .monospacedDigit()
                    .kerning(-0.3)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                GlassProgressBar(fraction: status.fraction, tint: budget.category.tint)
                    .accessibilityElement()
                    .accessibilityLabel(L("{category} budget", ["category": name]))
                    .accessibilityValue("\(Int((status.fraction * 100).rounded()))%")

                HStack(alignment: .firstTextBaseline) {
                    Text(L("of {amount}", ["amount": store.format(status.limit, in: budget.currency)]))
                        .font(FT.captionFont)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    if status.isOver {
                        Text(L("Over by {amount}", ["amount": store.format(status.spent - status.limit, in: budget.currency)]))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(FT.expense)
                            .monospacedDigit()
                    } else {
                        Text(L("{amount} left", ["amount": store.format(status.remaining, in: budget.currency)]))
                            .font(FT.captionFont)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
        .animation(.snappy, value: status.spent)
        .confirmationDialog(
            L("Delete the {category} budget?", ["category": name]),
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button(L("Delete budget"), role: .destructive) {
                store.deleteBudget(id: budget.id)
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("Only the monthly limit is removed. Your transactions are kept."))
        }
    }
}

// MARK: - Add / Edit sheet

private struct BudgetEditorSheet: View {
    @Environment(AppStore.self) private var store

    private let existing: Budget?
    private let categories: [Category]

    @State private var category: Category
    @State private var limitInput: Double?
    @State private var currency: CurrencyCode

    init(budget: Budget?, categories: [Category], defaultCurrency: CurrencyCode) {
        self.existing = budget
        self.categories = categories
        _category = State(initialValue: budget?.category ?? categories.first ?? .other)
        _limitInput = State(initialValue: budget?.limit)
        _currency = State(initialValue: budget?.currency ?? defaultCurrency)
    }

    private var canSave: Bool {
        FTFormat.isValidAmount(limitInput)
    }

    var body: some View {
        FTSheet(
            title: existing == nil ? L("New budget") : L("Edit budget"),
            saveTitle: existing == nil ? L("Add budget") : L("Save"),
            canSave: canSave,
            onSave: save
        ) {
            Section {
                Picker(L("Category"), selection: $category) {
                    ForEach(categories) { category in
                        Label(category.label, systemImage: category.icon)
                            .tag(category)
                    }
                }
                .pickerStyle(.menu)

                TextField(
                    L("Monthly limit"),
                    value: $limitInput,
                    format: .amount,
                    prompt: Text("0")
                )
                .monospacedDigit()

                if let limit = limitInput, !FTFormat.isValidAmount(limit) {
                    Text(Self.amountProblem(limit))
                        .font(.system(size: 12))
                        .foregroundStyle(FT.expense)
                }

                CurrencyPicker(selection: $currency)
            } footer: {
                Text(L("Spending in other currencies counts toward the limit at your saved rates."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent(L("Spent so far this month")) {
                    Text(store.format(
                        store.spentThisMonth(in: category, convertedTo: currency),
                        in: currency
                    ))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Why a typed limit can't be saved, in the web app's words.
    private static func amountProblem(_ value: Double) -> String {
        if !value.isFinite { return L("Enter a valid number.") }
        if value <= 0 { return L("Enter an amount greater than zero.") }
        return L("That amount is too large.")
    }

    private func save() {
        guard let limit = limitInput, FTFormat.isValidAmount(limit) else { return }
        if var budget = existing {
            budget.category = category
            budget.limit = limit
            budget.currency = currency
            store.updateBudget(budget)
        } else {
            store.addBudget(Budget(category: category, limit: limit, currency: currency))
        }
    }
}
