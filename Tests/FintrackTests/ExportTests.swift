import Testing
import Foundation
@testable import Fintrack

@Suite("Excel and JSON export", .serialized)
struct ExportTests {

    private func makeStore() -> AppStore {
        let store = AppStore(dataURL: makeTempDataURL())
        let cash = Account(name: "Cash & <co>", currency: .uzs)
        let loan = Account(name: "Loan", currency: .uzs, openingBalance: -900, kind: .debt, includeInTotal: false)
        store.addAccount(cash)
        store.addAccount(loan)
        store.addTransaction(Transaction(title: "Groceries", amount: 25_000, currency: .uzs, category: .groceries, kind: .expense, date: daysAgo(3), accountID: cash.id))
        store.addTransaction(Transaction(title: "Loan payment", amount: 300, currency: .uzs, category: .debtPayment, kind: .transfer, date: daysAgo(2), fromAccountID: cash.id, toAccountID: loan.id))
        store.addTransaction(Transaction(title: "=1+1", amount: 5.5, currency: .usd, category: .gifts, kind: .income, date: daysAgo(1), note: "line\u{07} two"))
        return store
    }

    @Test func workbookReadsBackNewestFirst() throws {
        let rows = try XlsxReader.readRows(XlsxWriter.write(DataExport.sheets(for: makeStore())))
        #expect(rows.count == 4)
        #expect(rows[1][3] == "=1+1")
        #expect(Double(rows[1][4]) == 5.5)
        #expect(rows[1][11] == "line two")
        #expect(rows[3][7] == "Cash & <co>")
    }

    @Test func debtPaymentsAreExpensesAndUntitledNotesStayEmpty() {
        let tx = DataExport.sheets(for: makeStore())[0]
        #expect(tx.rows[1][1] == .text(L("Expense")))
        #expect(tx.rows[1][8] == .text("Loan"))
        #expect(tx.rows[2][3] == .empty)
    }

    @Test func accountsCarryBalances() {
        let accounts = DataExport.sheets(for: makeStore())[1]
        #expect(accounts.rows.map { $0[2] } == [.number(-25_300), .number(-600)])
    }

    @Test func excelDayAndChecksumKnownValues() {
        let day = Calendar.current.date(from: DateComponents(year: 2024, month: 1, day: 1, hour: 23, minute: 30))!
        #expect(XlsxWriter.excelDay(day) == 45_292)
        #expect(XlsxWriter.crc32(Array("123456789".utf8)) == 0xCBF4_3926)
    }

    @Test func jsonBackupLoadsAsADataFile() throws {
        let store = makeStore()
        let url = makeTempDataURL()
        try store.encodedData().write(to: url)
        let again = AppStore(dataURL: url)
        #expect(again.transactions.count == 3 && again.accounts.count == 2 && again.loadError == nil)
    }
}
