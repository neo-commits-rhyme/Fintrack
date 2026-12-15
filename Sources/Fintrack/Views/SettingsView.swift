import SwiftUI

/// Settings: display currency, language, a read-only glance at exchange rates
/// (edited in the Converter), export, the about card, and a closed reset section (sample data / erase).
struct SettingsView: View {
    @Environment(AppStore.self) private var store

    @State private var isConfirmingReset = false
    @State private var isConfirmingErase = false
    @State private var isResetOpen = false

    var body: some View {
        FTScreen(L("Settings")) {
            VStack(alignment: .leading, spacing: FT.gridSpacing) {
                displayCurrencyCard
                languageCard
                exchangeRatesCard
                dataCard
                aboutCard
                resetCard
            }
            .frame(maxWidth: 680, alignment: .leading)
        }
    }

    // MARK: Display currency

    private var displayCurrencyCard: some View {
        @Bindable var store = store

        return GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                cardTitle(L("Display currency"))

                Picker(L("Show totals in"), selection: $store.displayCurrency) {
                    ForEach(CurrencyCode.allCases) { code in
                        Text("\(code.rawValue) (\(code.localizedName))")
                            .tag(code)
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .padding(.top, 2)

                exampleLine
                    .font(FT.captionFont)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: store.displayCurrency)
            }
        }
    }

    /// "Example: your balance is **$1,234.50**", with the amount set apart wherever the language puts it.
    private var exampleLine: Text {
        let sentence = L("Example: your balance is {amount}")
        let amount = Text(store.format(store.balance, in: store.displayCurrency))
            .fontWeight(.semibold)
            .monospacedDigit()
            .foregroundStyle(.primary)
        guard let slot = sentence.range(of: "{amount}") else { return Text(sentence) }
        return Text("\(String(sentence[..<slot.lowerBound]))\(amount)\(String(sentence[slot.upperBound...]))")
    }

    // MARK: Language

    private var languageCard: some View {
        @Bindable var language = LanguageSettings.shared

        return GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                cardTitle(L("Language"))
                // Each language is written in itself, so it can be found whatever is showing now.
                GlassSegmentedPicker(
                    options: Lang.allCases,
                    title: \.nativeName,
                    selection: $language.lang
                )
                // A group label, so each button keeps its own name (English, Русский, Oʻzbekcha) for VoiceOver.
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L("Language"))
            }
        }
    }

    // MARK: Exchange rates

    private var exchangeRatesCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                cardTitle(L("Exchange rates"))

                Text(L("Fintrack never fetches rates from the internet. Every conversion uses the rates you set."))
                    .font(FT.captionFont)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 8) {
                    rateRow(for: .usd)
                    rateRow(for: .eur)
                }
                .padding(.vertical, 2)

                Button {
                    store.activeSection = .converter
                } label: {
                    Label(L("Edit rates in Converter"), systemImage: "arrow.left.arrow.right")
                }
                .buttonStyle(.glass)
            }
        }
    }

    private func rateRow(for code: CurrencyCode) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("1 \(code.rawValue)")
                .font(FT.bodyFont)
            Spacer()
            Text("= \(store.format(currentRate(for: code), in: .uzs))")
                .font(FT.bodyFont)
                .fontWeight(.semibold)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .animation(.snappy, value: currentRate(for: code))
    }

    private func currentRate(for code: CurrencyCode) -> Double {
        store.rates[code] ?? CurrencyCode.defaultRates[code] ?? 1
    }

    // MARK: Data

    private var dataCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                cardTitle(L("Data"))

                exportRow(
                    L("Export to Excel"),
                    detail: L("Transactions, accounts, budgets and goals as a spreadsheet. Opens in Excel, Numbers and Google Sheets.")
                ) { DataExport.exportExcel(store) }

                exportRow(
                    L("Export JSON"),
                    detail: L("A full backup. The web app can import it.")
                ) { DataExport.exportJSON(store) }
            }
        }
    }

    private func exportRow(_ title: String, detail: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button(title, action: action)
                .buttonStyle(.glass)
                .fixedSize()
            Text(detail)
                .font(FT.captionFont)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }

    // MARK: About

    private var aboutCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    BrandMark(size: 44)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Fintrack 1.1")
                            .font(.system(size: 17, weight: .semibold))
                        Text(L("Personal finance for macOS"))
                            .font(FT.captionFont)
                            .foregroundStyle(.secondary)
                    }
                }

                Text(L("Budgets, goals and a converter that trusts your rates. Built with SwiftUI and Liquid Glass; the web app shares the same file."))
                    .font(FT.captionFont)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(countsLine)
                    .font(FT.captionFont)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy, value: countsLine)
            }
        }
    }

    private var countsLine: String {
        [
            L("{n} transaction|{n} transactions", ["n": store.transactions.count]),
            L("{n} budget|{n} budgets", ["n": store.budgets.count]),
            L("{n} goal|{n} goals", ["n": store.goals.count]),
            L("{n} account|{n} accounts", ["n": store.accounts.count]),
        ]
        .joined(separator: " · ")
    }

    // MARK: Reset

    /// Sample data and erase: rarely needed and hard to undo, so they sit last and closed.
    private var resetCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    withAnimation(.snappy) { isResetOpen.toggle() }
                } label: {
                    HStack {
                        Text(L("Reset data"))
                            .font(.system(size: 15, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .rotationEffect(.degrees(isResetOpen ? 90 : 0))
                    }
                    .foregroundStyle(.secondary)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityValue(isResetOpen ? L("Expanded") : L("Collapsed"))

                if isResetOpen {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Button(L("Load sample data")) {
                            isConfirmingReset = true
                        }
                        .buttonStyle(.glass)
                        .confirmationDialog(
                            L("Load sample data?"),
                            isPresented: $isConfirmingReset,
                            titleVisibility: .visible
                        ) {
                            Button(L("Load sample data")) {
                                store.resetToSampleData()
                            }
                            Button(L("Cancel"), role: .cancel) {}
                        } message: {
                            Text(L("Your transactions, budgets, goals and accounts will be replaced with a demo dataset. Your display currency and exchange rates are kept."))
                        }

                        Text(L("Replaces your transactions, budgets, goals and accounts with a demo dataset."))
                            .font(FT.captionFont)
                            .foregroundStyle(.secondary)

                        Spacer(minLength: 0)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Button(L("Erase all data"), role: .destructive) {
                            isConfirmingErase = true
                        }
                        .buttonStyle(.glass)
                        .tint(FT.expense)
                        .confirmationDialog(
                            L("Erase all data?"),
                            isPresented: $isConfirmingErase,
                            titleVisibility: .visible
                        ) {
                            Button(L("Erase everything"), role: .destructive) {
                                store.eraseAll()
                            }
                            Button(L("Cancel"), role: .cancel) {}
                        } message: {
                            Text(L("Every transaction, budget, goal and account will be permanently deleted. This cannot be undone."))
                        }

                        Text(L("Removes every transaction, budget, goal and account. This cannot be undone."))
                            .font(FT.captionFont)
                            .foregroundStyle(.secondary)

                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    // MARK: Shared bits

    private func cardTitle(_ title: String) -> some View {
        Text(title)
            .font(FT.taglineFont)
            .kerning(-0.2)
    }
}
