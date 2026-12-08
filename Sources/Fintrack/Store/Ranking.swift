import Foundation

/// "Most used first" rankings for the transaction sheet — the same rules as the web app
/// (web/src/core/analytics.ts: frequentCategories, frequentAccounts).
enum Ranking {

    /// The user's most-used categories for a form kind, most frequent first (ties: most recently used first),
    /// padded with the default order so there are `limit` of them when that many exist.
    /// Expense counts spending (debt payments included); income counts income and loans received.
    static func frequentCategories(_ transactions: [Transaction], kind: TransactionKind, allowed: [Category], limit: Int = 5) -> [Category] {
        var stats: [Category: (count: Int, last: Date)] = [:]
        for t in transactions {
            let matches: Bool
            switch kind {
            case .expense: matches = t.kind == .expense || (t.kind == .transfer && t.category == .debtPayment)
            case .income: matches = t.kind == .income || (t.kind == .transfer && t.category == .loanReceived)
            case .transfer: matches = false
            }
            guard matches, allowed.contains(t.category) else { continue }
            if let s = stats[t.category] {
                stats[t.category] = (s.count + 1, max(s.last, t.date))
            } else {
                stats[t.category] = (1, t.date)
            }
        }
        let used = stats.sorted { a, b in
            a.value.count != b.value.count ? a.value.count > b.value.count : a.value.last > b.value.last
        }.map(\.key)
        let defaults = (kind == .income ? Category.incomeCategories : Category.expenseCategories)
            .filter { allowed.contains($0) && !used.contains($0) }
        return Array((used + defaults).prefix(limit))
    }

    enum AccountRole { case account, from, to }

    /// Account ids by how often transactions use them in the given roles, most used first; ties go to the most
    /// recently used, then to the order given. Accounts never used keep the given order at the end.
    static func frequentAccounts(_ transactions: [Transaction], ids: [UUID], roles: [AccountRole] = [.account, .from, .to]) -> [UUID] {
        var stats: [UUID: (count: Int, last: Date)] = [:]
        let allowed = Set(ids)
        func bump(_ id: UUID?, _ date: Date) {
            guard let id, allowed.contains(id) else { return }
            if let s = stats[id] { stats[id] = (s.count + 1, max(s.last, date)) } else { stats[id] = (1, date) }
        }
        for t in transactions {
            for role in roles {
                switch role {
                case .account: bump(t.accountID, t.date)
                case .from: bump(t.fromAccountID, t.date)
                case .to: bump(t.toAccountID, t.date)
                }
            }
        }
        let position = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        return ids.sorted { a, b in
            switch (stats[a], stats[b]) {
            case let (sa?, sb?):
                if sa.count != sb.count { return sa.count > sb.count }
                if sa.last != sb.last { return sa.last > sb.last }
                return position[a]! < position[b]!
            case (.some, nil): return true
            case (nil, .some): return false
            default: return position[a]! < position[b]!
            }
        }
    }
}
