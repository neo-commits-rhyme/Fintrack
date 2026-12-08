import Testing
import Foundation
@testable import Fintrack

/// Behaviour the Mac app shares with the web app: account colour/order in the file, "most used" ranking,
/// and the interface languages.
@Suite(.serialized) struct ParityTests {

    @Test func accountColourAndOrderRoundTripAndTolerateBadValues() throws {
        let json = #"[{"name":"A","currency":"UZS","color":"green","order":2},{"name":"B","currency":"UZS","color":"chartreuse","order":"first"}]"#
        let accounts = try JSONDecoder().decode([Account].self, from: Data(json.utf8))
        #expect(accounts[0].color == .green && accounts[0].order == 2)
        #expect(accounts[1].color == nil && accounts[1].order == nil)
        let again = try JSONDecoder().decode([Account].self, from: JSONEncoder().encode(accounts))
        #expect(again[0].color == .green && again[0].order == 2)
    }

    @Test func frequentCategoriesRanksByUseThenRecencyAndPads() {
        func exp(_ c: Fintrack.Category, _ n: Int) -> Transaction {
            Transaction(title: "t", amount: 1, currency: .uzs, category: c, kind: .expense, date: daysAgo(n))
        }
        let list = [exp(.taxi, 1), exp(.taxi, 2), exp(.taxi, 3), exp(.health, 5), exp(.health, 6), exp(.gaming, 9), exp(.travel, 2)]
        #expect(Ranking.frequentCategories(list, kind: .expense, allowed: Fintrack.Category.expenseCategories)
                == [.taxi, .health, .travel, .gaming, .groceries])
        #expect(Ranking.frequentCategories([], kind: .expense, allowed: Fintrack.Category.expenseCategories)
                == Array(Fintrack.Category.expenseCategories.prefix(5)))
    }

    @Test func frequentAccountsRanksRolesSeparately() {
        let (a, b, c) = (UUID(), UUID(), UUID())
        var t1 = Transaction(title: "t", amount: 1, currency: .uzs, category: .transfer, kind: .transfer, date: daysAgo(3))
        t1.fromAccountID = a; t1.toAccountID = b
        var t2 = t1; t2.id = UUID(); t2.date = daysAgo(2); t2.toAccountID = c
        var t3 = t1; t3.id = UUID(); t3.date = daysAgo(1); t3.fromAccountID = c; t3.toAccountID = b
        #expect(Ranking.frequentAccounts([t1, t2, t3], ids: [a, b, c], roles: [.from]) == [a, c, b])
        #expect(Ranking.frequentAccounts([t1, t2, t3], ids: [a, b, c], roles: [.to]) == [b, c, a])
    }

    @Test func translationsFallBackAndPluralize() {
        let saved = L10n.current
        defer { L10n.current = saved }
        L10n.current = .ru
        #expect(L("A sentence nobody translated") == "A sentence nobody translated")
        #expect(L("Today") != "Today")
        let key = "{n} transaction|{n} transactions"
        #expect(L(key, ["n": 1]).hasPrefix("1 "))
        #expect(L(key, ["n": 2]) != L(key, ["n": 5]).replacingOccurrences(of: "5", with: "2"))
        #expect(L10n.dayMonth(12, 10) == "12 ноября")
        L10n.current = .uz
        #expect(L10n.dayMonth(12, 10, year: 2025) == "2025-yil 12-noyabr")
        L10n.current = .en
        #expect(L(key, ["n": 1]) == "1 transaction" && L(key, ["n": 3]) == "3 transactions")
    }
}
