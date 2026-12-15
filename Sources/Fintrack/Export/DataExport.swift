import AppKit
import UniformTypeIdentifiers

/// Exporting the user's data: a readable Excel workbook, or the raw fintrack.json backup.
/// The tables mirror the web app's `web/src/export/workbook.ts`, in the interface language.
enum DataExport {

    static func sheets(for store: AppStore) -> [XlsxWriter.Sheet] {
        let dc = store.displayCurrency

        /// Rounded to the currency's precision, so converted amounts don't carry float noise into the sheet.
        func money(_ amount: Double, _ currency: CurrencyCode) -> XlsxWriter.Cell {
            let scale = pow(10, Double(currency.fractionDigits))
            return .number((amount * scale).rounded(.toNearestOrAwayFromZero) / scale)
        }
        func inDisplay(_ amount: Double, _ currency: CurrencyCode) -> XlsxWriter.Cell {
            money(store.convert(amount, from: currency, to: dc), dc)
        }
        func text(_ s: String?) -> XlsxWriter.Cell { s.map { .text($0) } ?? .empty }
        func accountName(_ id: UUID?, _ stored: String? = nil) -> XlsxWriter.Cell {
            text(store.accounts.first { $0.id == id }?.name ?? stored)
        }
        // Debt payments are stored as transfers but the app counts them as spending, so the sheet calls them expenses too.
        func kind(_ t: Transaction) -> String {
            switch t.kind {
            case .income: L("Income")
            case .expense: L("Expense")
            case .transfer: t.category == .debtPayment ? L("Expense") : L("Transfer")
            }
        }

        return [
            .init(
                name: L("Transactions"),
                header: [L("Date"), L("Kind"), L("Category"), L("Note"), L("Amount"), L("Currency"), L("Amount in {currency}", ["currency": dc.rawValue]),
                         L("Account"), L("To account"), L("Amount received"), L("Received in"), L("Details")],
                rows: store.transactions.sorted { $0.date > $1.date }.map { t in
                    let isTransfer = t.kind == .transfer
                    return [
                        .day(t.date), .text(kind(t)), .text(t.category.label),
                        t.title == t.category.title ? .empty : .text(t.title),
                        .number(t.amount), .text(t.currency.rawValue), inDisplay(t.amount, t.currency),
                        isTransfer ? accountName(t.fromAccountID, t.fromAccount) : accountName(t.accountID),
                        isTransfer ? accountName(t.toAccountID, t.toAccount) : .empty,
                        t.toAmount.map { .number($0) } ?? .empty,
                        t.toAmount == nil ? .empty : text(t.toCurrency?.rawValue),
                        .text(t.note),
                    ]
                },
                widths: [12, 12, 20, 30, 16, 10, 18, 20, 20, 18, 20, 30]
            ),
            .init(
                name: L("Accounts"),
                header: [L("Name"), L("Kind"), L("Current balance"), L("Currency"), L("Amount in {currency}", ["currency": dc.rawValue]), L("Count in total")],
                rows: store.accounts.map { a in
                    let balance = store.balance(of: a)
                    return [.text(a.name), .text(L(a.kind.title)), money(balance, a.currency), .text(a.currency.rawValue),
                            inDisplay(balance, a.currency), .text(a.includeInTotal ? L("Yes") : L("No"))]
                },
                widths: [24, 14, 18, 10, 18, 18]
            ),
            .init(
                name: L("Budgets"),
                header: [L("Category"), L("Monthly limit"), L("Spent this month"), L("Currency")],
                rows: store.budgets.map { b in
                    [.text(b.category.label), .number(b.limit), money(store.spentThisMonth(in: b.category, convertedTo: b.currency), b.currency), .text(b.currency.rawValue)]
                },
                widths: [24, 18, 18, 10]
            ),
            .init(
                name: L("Goals"),
                header: [L("Name"), L("Target"), L("Saved so far"), L("Currency"), L("Deadline")],
                rows: store.goals.map { g in
                    [.text(g.name), .number(g.target), money(g.saved, g.currency), .text(g.currency.rawValue), g.deadline.map { .day($0) } ?? .empty]
                },
                widths: [28, 18, 18, 10, 14]
            ),
        ]
    }

    /// "Fintrack 2026-12-15.xlsx"
    static func fileName(_ ext: String, on date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "Fintrack %04d-%02d-%02d.%@", c.year!, c.month!, c.day!, ext)
    }

    // MARK: Saving

    @MainActor static func exportExcel(_ store: AppStore) {
        save(name: fileName("xlsx"), type: UTType(filenameExtension: "xlsx") ?? .data) { XlsxWriter.write(sheets(for: store)) }
    }

    @MainActor static func exportJSON(_ store: AppStore) {
        save(name: fileName("json"), type: .json) { try store.encodedData() }
    }

    @MainActor private static func save(name: String, type: UTType, contents: () throws -> Data) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [type]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try contents().write(to: url, options: .atomic)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            let alert = NSAlert()
            alert.messageText = L("Couldn’t save the file")
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
