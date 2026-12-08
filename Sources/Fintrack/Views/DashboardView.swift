import SwiftUI
import Charts

/// Home screen: the total balance with shortcuts to the other sections, a row into Monitoring,
/// this month's flows, a 30-day spending chart, category breakdown, budget health, and recent activity.
struct DashboardView: View {
    @Environment(AppStore.self) private var store

    /// A brand-new user gets one clear first step instead of a stack of empty sections.
    private var isNew: Bool { store.accounts.isEmpty && store.transactions.isEmpty }

    var body: some View {
        FTScreen(L("Dashboard")) {
            heroCard
            monitoringRow

            if isNew {
                startCard
            } else {
                statRow

                DashboardGroup(L("Spending, last 30 days")) {
                    spendingChartCard
                }

                HStack(alignment: .top, spacing: FT.gridSpacing) {
                    DashboardGroup(L("Top categories")) { topCategoriesCard }
                        .frame(maxWidth: .infinity)
                    DashboardGroup(L("Budgets")) { budgetsCard }
                        .frame(maxWidth: .infinity)
                }

                DashboardGroup(L("Recent activity")) {
                    recentActivityCard
                } trailing: {
                    Button(L("Show all")) { store.activeSection = .transactions }
                        .buttonStyle(.link)
                        .font(.system(size: 13, weight: .medium))
                }
            }
        }
    }

    // MARK: Hero balance

    private var heroCard: some View {
        GlassCard(padding: 28) {
            VStack(spacing: 8) {
                Text(L("Total balance"))
                    .font(FT.captionFont)
                    .foregroundStyle(.secondary)

                CenteredBalanceSplit()

                if store.balancesByCurrency.count > 1 {
                    Text(L("≈ {amount} at your rates", ["amount": store.format(store.balance, in: store.displayCurrency)]))
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }

                HStack(spacing: 36) {
                    ForEach([AppSection.accounts, .budgets, .goals]) { section in
                        ShortcutButton(section: section)
                    }
                }
                .padding(.top, 16)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L("Sections"))
            }
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Total balance"))
    }

    // MARK: Monitoring row

    private var monitoringRow: some View {
        let net = store.monthIncome - store.monthExpense
        let netText = (net > 0 ? "+" : "") + store.format(net, in: store.displayCurrency)
        return LinkRow {
            store.activeSection = .transactions
        } label: {
            ShortcutIcon(systemImage: AppSection.transactions.icon, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(L("Monitoring"))
                    .font(.system(size: 15, weight: .semibold))
                Text(L("{amount} net this month", ["amount": netText]))
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 12)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: First step

    private var startCard: some View {
        GlassCard {
            VStack(spacing: 10) {
                Image(systemName: "creditcard")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.secondary)
                Text(L("Start with your accounts"))
                    .font(.system(size: 17, weight: .semibold))
                Text(L("Add the cash, cards and savings you have, then press ⌘N whenever you spend or get paid."))
                    .font(FT.captionFont)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    store.activeSection = .accounts
                } label: {
                    Label(L("New account"), systemImage: "plus")
                }
                .buttonStyle(.glassProminent)
                .padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
        }
    }

    // MARK: Stat tiles

    private var statRow: some View {
        let month = L10n.monthTitle(of: Date())
        return HStack(alignment: .top, spacing: FT.gridSpacing) {
            StatTile(
                title: L("Income · {month}", ["month": month]),
                value: store.format(store.monthIncome, in: store.displayCurrency),
                icon: "arrow.up.right",
                tint: FT.income
            )
            StatTile(
                title: L("Spending · {month}", ["month": month]),
                value: store.format(store.monthExpense, in: store.displayCurrency),
                icon: "arrow.down.right",
                tint: FT.expense
            )
        }
    }

    // MARK: 30-day spending chart

    private var spendingChartCard: some View {
        let days = store.dailyExpenses(lastDays: 30)
        return GlassCard {
            if days.contains(where: { $0.amount > 0 }) {
                SpendingAreaChart(days: days, currency: store.displayCurrency)
            } else {
                EmptyStateView(
                    icon: "chart.xyaxis.line",
                    title: L("No spending recorded"),
                    message: L("Add expenses to see your spending here.")
                )
            }
        }
    }

    // MARK: Top categories

    private var topCategoriesCard: some View {
        let breakdown = store.monthSpendingByCategory
        let top = Array(breakdown.prefix(5))
        return GlassCard {
            if top.isEmpty {
                EmptyStateView(
                    icon: "chart.pie",
                    title: L("Nothing spent this month"),
                    message: L("Add an expense to see it here by category.")
                )
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    donutChart(top)

                    VStack(spacing: 12) {
                        ForEach(top, id: \.category) { item in
                            HStack(spacing: 10) {
                                CategoryBadge(category: item.category, size: 26)
                                Text(item.category.label)
                                    .font(.system(size: 14, weight: .medium))
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text(store.format(item.amount, in: store.displayCurrency))
                                    .font(.system(size: 14, weight: .semibold))
                                    .monospacedDigit()
                            }
                        }
                    }

                    if breakdown.count > top.count {
                        Text(L("+ {n} smaller category|+ {n} smaller categories", ["n": breakdown.count - top.count]))
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }

    private func donutChart(_ top: [(category: Category, amount: Double)]) -> some View {
        Chart(top, id: \.category) { item in
            SectorMark(
                angle: .value("Amount", item.amount),
                innerRadius: .ratio(0.62),
                angularInset: 1.5
            )
            .foregroundStyle(item.category.tint.gradient)
            .cornerRadius(3)
            .accessibilityLabel(item.category.label)
            .accessibilityValue(store.format(item.amount, in: store.displayCurrency))
        }
        .chartLegend(.hidden)
        .chartBackground { proxy in
            GeometryReader { geo in
                if let anchor = proxy.plotFrame {
                    let frame = geo[anchor]
                    VStack(spacing: 2) {
                        Text(FTFormat.compactMoney(store.monthExpense, currency: store.displayCurrency))
                            .font(.system(size: 17, weight: .semibold))
                            .monospacedDigit()
                        Text(L("this month"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .position(x: frame.midX, y: frame.midY)
                }
            }
        }
        .frame(height: 190)
        .animation(.snappy, value: store.transactions)
        .accessibilityLabel(L("Spending by category"))
    }

    // MARK: Budgets

    private var budgetsCard: some View {
        GlassCard {
            if store.budgets.isEmpty {
                EmptyStateView(
                    icon: "gauge.with.needle",
                    title: L("No budgets yet"),
                    message: L("Set monthly limits in Budgets to track them here.")
                )
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    // Over-budget first, then the fullest: the four that
                    // need attention, not the first four entered.
                    ForEach(store.budgets.sorted { store.status(of: $0).fraction > store.status(of: $1).fraction }.prefix(4)) { budget in
                        budgetRow(budget)
                    }
                }
                .animation(.snappy, value: store.transactions)
            }
        }
    }

    private func budgetRow(_ budget: Budget) -> some View {
        let status = store.status(of: budget)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(budget.category.label)
                    .font(.system(size: 14, weight: .medium))
                Spacer(minLength: 8)
                if status.isOver {
                    Text(L("Over by {amount}", ["amount": store.format(status.spent - status.limit, in: budget.currency)]))
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(FT.expense)
                }
            }
            GlassProgressBar(fraction: status.fraction, tint: budget.category.tint)
                .accessibilityLabel(L("{category} budget", ["category": budget.category.label]))
            Text(L("{spent} of {limit}", [
                "spent": store.format(status.spent, in: budget.currency),
                "limit": store.format(status.limit, in: budget.currency),
            ]))
            .font(.system(size: 12))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }

    // MARK: Recent activity

    private var recentActivityCard: some View {
        let recent = Array(store.transactions.prefix(6))
        return GlassCard {
            if recent.isEmpty {
                EmptyStateView(
                    icon: "list.bullet.rectangle.portrait",
                    title: L("No activity yet"),
                    message: L("Transactions you add will show up here, newest first.")
                )
            } else {
                VStack(spacing: 14) {
                    ForEach(recent) { transaction in
                        transactionRow(transaction)
                    }
                }
                .animation(.snappy, value: store.transactions)
            }
        }
    }

    private func transactionRow(_ transaction: Transaction) -> some View {
        HStack(spacing: 12) {
            CategoryBadge(category: transaction.category, size: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(transaction.displayTitle)
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(1)
                Text(FTFormat.dayLabel(transaction.date))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            VStack(alignment: .trailing, spacing: 2) {
                Text(store.signedDisplayAmount(transaction))
                    .font(.system(size: 14, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(transaction.kind == .income ? FT.income : Color.primary)
                if transaction.currency != store.displayCurrency {
                    Text(store.format(transaction.amount, in: transaction.currency))
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Section group

/// A heading with its card. The heading sits 10pt from its own card and 28pt from the block above
/// (16pt stack spacing + 12pt here), so the pair reads as one group.
private struct DashboardGroup<Content: View, Trailing: View>: View {
    var title: String
    @ViewBuilder var content: Content
    @ViewBuilder var trailing: Trailing

    init(_ title: String, @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.content = content()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title)
                    .font(FT.taglineFont)
                    .kerning(-0.2)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                trailing
            }
            content
        }
        .padding(.top, 12)
    }
}

// MARK: - Hero pieces

/// The headline balance, centred: the display currency (or largest holding) big, every other
/// currency as a chip with its own amount and what it is worth at your rates.
private struct CenteredBalanceSplit: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let split = store.balancesByCurrency
        VStack(spacing: 10) {
            if let primary = split.first {
                Text(store.format(primary.amount, in: primary.currency))
                    .font(.system(size: 44, weight: .semibold))
                    .monospacedDigit()
                    .kerning(-0.5)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
            }
            if split.count > 1 {
                CenteredFlow(spacing: 8) {
                    ForEach(split.dropFirst(), id: \.currency) { item in
                        chip(item.currency, item.amount)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L("Also held in"))
            }
        }
        .animation(.snappy, value: store.balanceSplitText)
    }

    private func chip(_ currency: CurrencyCode, _ amount: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(store.format(amount, in: currency))
                .font(.system(size: 15, weight: .semibold))
                .monospacedDigit()
            Text("≈ \(store.formatInDisplay(amount, from: currency))")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.quaternary, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// Lays children out in rows that wrap, each row centred.
private struct CenteredFlow: Layout {
    var spacing: CGFloat = 8

    private func rows(_ subviews: Subviews, width: CGFloat) -> [[(index: Int, size: CGSize)]] {
        var rows: [[(index: Int, size: CGSize)]] = [[]]
        var lineWidth: CGFloat = 0
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].isEmpty, lineWidth + spacing + size.width > width {
                rows.append([])
                lineWidth = 0
            }
            lineWidth += (rows[rows.count - 1].isEmpty ? 0 : spacing) + size.width
            rows[rows.count - 1].append((i, size))
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = rows(subviews, width: width)
        let widest = rows.map { row in row.reduce(0) { $0 + $1.size.width } + spacing * CGFloat(max(0, row.count - 1)) }.max() ?? 0
        let height = rows.map { $0.map(\.size.height).max() ?? 0 }.reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            let rowWidth = row.reduce(0) { $0 + $1.size.width } + spacing * CGFloat(max(0, row.count - 1))
            let rowHeight = row.map(\.size.height).max() ?? 0
            var x = bounds.midX - rowWidth / 2
            for item in row {
                subviews[item.index].place(at: CGPoint(x: x, y: y + (rowHeight - item.size.height) / 2), proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += rowHeight + spacing
        }
    }
}

/// The round accent icon used by the hero shortcuts and the Monitoring row.
private struct ShortcutIcon: View {
    var systemImage: String
    var size: CGFloat = 60
    var highlighted = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.36, weight: .medium))
            .foregroundStyle(FT.accent)
            .frame(width: size, height: size)
            .background(FT.accent.opacity(highlighted ? 0.24 : 0.14), in: .circle)
    }
}

/// One of the round Accounts / Budgets / Goals buttons under the balance.
private struct ShortcutButton: View {
    var section: AppSection
    @Environment(AppStore.self) private var store
    @State private var hovering = false

    var body: some View {
        Button {
            store.activeSection = section
        } label: {
            VStack(spacing: 8) {
                ShortcutIcon(systemImage: section.icon, highlighted: hovering)
                Text(section.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
            }
            .frame(minWidth: 72)
            .contentShape(.rect)
        }
        .buttonStyle(.pressScale)
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.15), value: hovering)
    }
}

/// A full-width card that works as one button (the Monitoring row), with a hover wash.
private struct LinkRow<Label: View>: View {
    var action: () -> Void
    @ViewBuilder var label: Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) { label }
                .padding(.leading, 12)
                .padding(.trailing, 18)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .background(.primary.opacity(hovering ? 0.04 : 0), in: .rect(cornerRadius: FT.cardRadius, style: .continuous))
                .contentShape(.rect(cornerRadius: FT.cardRadius))
                .glassCard()
        }
        .buttonStyle(.pressScale)
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.15), value: hovering)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Spending chart

/// The last 30 days as a smooth area: days summed into 3-day points, the line in the accent colour over a
/// soft wash, hollow dots on the points, and a hover crosshair with the total and the date range.
private struct SpendingAreaChart: View {
    var days: [DailyAmount]
    var currency: CurrencyCode
    var bucket = 3

    @State private var hovered: Int? = nil

    struct Point: Identifiable {
        var start: Date
        var end: Date
        var amount: Double
        var id: Date { end }
    }

    /// Oldest first; the newest point always ends today, so a short first chunk is the oldest one.
    private var series: [Point] {
        var out: [Point] = []
        var end = days.count
        while end > 0 {
            let chunk = days[max(0, end - bucket)..<end]
            out.insert(Point(start: chunk.first!.date, end: chunk.last!.date, amount: chunk.reduce(0) { $0 + $1.amount }), at: 0)
            end -= bucket
        }
        return out
    }

    private func span(_ p: Point) -> String {
        Calendar.current.isDate(p.start, inSameDayAs: p.end)
            ? L10n.shortDay(p.end)
            : "\(L10n.shortDay(p.start)) – \(L10n.shortDay(p.end))"
    }

    var body: some View {
        let series = series
        // A date label on every third point, always including the latest.
        let labelled = series.indices.filter { (series.count - 1 - $0) % 3 == 0 }.map { series[$0].end }

        Chart {
            ForEach(series) { p in
                AreaMark(x: .value("Day", p.end), y: .value("Spent", p.amount))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(
                        colors: [FT.accent.opacity(0.30), FT.accent.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                LineMark(x: .value("Day", p.end), y: .value("Spent", p.amount))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(FT.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            if let hovered, series.indices.contains(hovered) {
                RuleMark(x: .value("Day", series[hovered].end))
                    .foregroundStyle(.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            ForEach(Array(series.enumerated()), id: \.element.id) { index, p in
                PointMark(x: .value("Day", p.end), y: .value("Spent", p.amount))
                    .symbol {
                        if index == hovered {
                            Circle()
                                .fill(FT.accent)
                                .overlay(Circle().strokeBorder(.background, lineWidth: 2))
                                .frame(width: 12, height: 12)
                        } else {
                            Circle()
                                .fill(.background)
                                .overlay(Circle().strokeBorder(FT.accent, lineWidth: 2))
                                .frame(width: 9, height: 9)
                        }
                    }
                    .accessibilityLabel(span(p))
                    .accessibilityValue(FTFormat.money(p.amount, currency: currency))
            }
        }
        .chartXScale(domain: (series.first?.end ?? Date())...(series.last?.end ?? Date()))
        .chartXAxis {
            AxisMarks(values: labelled) { value in
                AxisGridLine().foregroundStyle(.clear)
                AxisValueLabel(anchor: anchor(for: value.as(Date.self), in: series)) {
                    if let date = value.as(Date.self) {
                        Text(L10n.shortDay(date))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(FTFormat.compactMoney(amount, currency: currency))
                            .monospacedDigit()
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                let plot = proxy.plotFrame.map { geo[$0] } ?? .zero
                Rectangle()
                    .fill(.clear)
                    .contentShape(.rect)
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            hovered = nearest(to: location.x - plot.minX, proxy: proxy, series: series)
                        case .ended:
                            hovered = nil
                        }
                    }
                if let hovered, series.indices.contains(hovered),
                   let x = proxy.position(forX: series[hovered].end),
                   let y = proxy.position(forY: series[hovered].amount) {
                    tooltip(series[hovered])
                        .fixedSize()
                        .position(
                            x: min(max(plot.minX + x, plot.minX + 70), plot.maxX - 70),
                            // Above the point, or below it when the point is near the top.
                            y: plot.minY + (y < 48 ? y + 34 : y - 34)
                        )
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: 220)
        .animation(.snappy, value: days.map(\.amount))
        .accessibilityLabel(L("Spending for the last {days} days, in {bucket}-day totals", ["days": days.count, "bucket": bucket]))
    }

    private func anchor(for date: Date?, in series: [Point]) -> UnitPoint {
        guard let date else { return .top }
        if date == series.last?.end { return .topTrailing }
        if date == series.first?.end { return .topLeading }
        return .top
    }

    private func nearest(to x: CGFloat, proxy: ChartProxy, series: [Point]) -> Int? {
        guard !series.isEmpty else { return nil }
        var best: Int? = nil
        var bestDistance = CGFloat.infinity
        for (i, p) in series.enumerated() {
            guard let px = proxy.position(forX: p.end) else { continue }
            let d = abs(px - x)
            if d < bestDistance { bestDistance = d; best = i }
        }
        return best
    }

    private func tooltip(_ p: Point) -> some View {
        VStack(spacing: 2) {
            Text(FTFormat.money(p.amount, currency: currency))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
            Text(span(p))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: .rect(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.quaternary, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }
}
