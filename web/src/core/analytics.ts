import { convert, type CurrencyCode } from './currency'
import { expenseCategories, incomeCategories, type Category } from './category'
import {
  isLoanReceived, isSpending, signedAmount, type Account, type AppData, type Budget, type Transaction,
} from './models'
import { addDays, isSameDay, isSameMonth, parseISO, startOfDay } from './dates'

export interface DailyAmount { date: Date; amount: number }
export interface BudgetStatus { spent: number; limit: number; remaining: number; fraction: number; isOver: boolean }

export function inDisplay(data: AppData, amount: number, from: CurrencyCode): number {
  return convert(data.rates, amount, from, data.displayCurrency)
}

export function findAccount(data: AppData, id: string | undefined): Account | undefined {
  if (!id) return undefined
  return data.accounts.find((a) => a.id === id)
}

/** Current balance in the account's own currency: opening + linked activity. */
export function balanceOf(data: AppData, account: Account): number {
  let total = account.openingBalance
  for (const t of data.transactions) {
    const conv = (amt: number) => convert(data.rates, amt, t.currency, account.currency)
    if (t.kind === 'income' && t.accountID === account.id) total += conv(t.amount)
    else if (t.kind === 'expense' && t.accountID === account.id) total -= conv(t.amount)
    else if (t.kind === 'transfer') {
      if (t.fromAccountID === account.id) total -= conv(t.amount)
      if (t.toAccountID === account.id) {
        // A fixed received amount beats re-pricing at today's rate.
        total += t.toAmount != null && t.toCurrency
          ? convert(data.rates, t.toAmount, t.toCurrency, account.currency)
          : conv(t.amount)
      }
    }
  }
  return total
}

/** Counted accounts' balances summed in the display currency. */
export function totalAccountsBalance(data: AppData): number {
  return data.accounts
    .filter((a) => a.includeInTotal)
    .reduce((sum, a) => sum + inDisplay(data, balanceOf(data, a), a.currency), 0)
}

/** Headline balance: counted accounts + unlinked income/expense; plain ledger when there are no accounts. */
export function headlineBalance(data: AppData): number {
  if (data.accounts.length === 0) {
    return data.transactions.reduce((s, t) => s + inDisplay(data, signedAmount(t), t.currency), 0)
  }
  const unlinked = data.transactions
    .filter((t) => t.kind !== 'transfer' && !t.accountID)
    .reduce((s, t) => s + inDisplay(data, signedAmount(t), t.currency), 0)
  return totalAccountsBalance(data) + unlinked
}

/** The headline balance split per currency, display currency first, zero balances dropped. */
export function balancesByCurrency(data: AppData): { currency: CurrencyCode; amount: number }[] {
  const totals = new Map<CurrencyCode, number>()
  const add = (c: CurrencyCode, v: number) => totals.set(c, (totals.get(c) ?? 0) + v)
  if (data.accounts.length === 0) {
    for (const t of data.transactions) if (t.kind !== 'transfer') add(t.currency, signedAmount(t))
  } else {
    for (const a of data.accounts) if (a.includeInTotal) add(a.currency, balanceOf(data, a))
    for (const t of data.transactions) if (t.kind !== 'transfer' && !t.accountID) add(t.currency, signedAmount(t))
  }
  const nonZero = [...totals.entries()].filter(([, v]) => Math.abs(v) >= 0.005).map(([currency, amount]) => ({ currency, amount }))
  if (nonZero.length === 0) return [{ currency: data.displayCurrency, amount: 0 }]
  return nonZero.sort((a, b) => {
    if (a.currency === data.displayCurrency) return -1
    if (b.currency === data.displayCurrency) return 1
    return Math.abs(inDisplay(data, b.amount, b.currency)) - Math.abs(inDisplay(data, a.amount, a.currency))
  })
}

function inMonth(t: Transaction, now: Date): boolean {
  return isSameMonth(parseISO(t.date), now)
}

export function monthIncome(data: AppData, now = new Date()): number {
  return data.transactions
    .filter((t) => t.kind === 'income' && inMonth(t, now))
    .reduce((s, t) => s + inDisplay(data, t.amount, t.currency), 0)
}

export function monthExpense(data: AppData, now = new Date()): number {
  return data.transactions
    .filter((t) => isSpending(t) && inMonth(t, now))
    .reduce((s, t) => s + inDisplay(data, t.amount, t.currency), 0)
}

/** Current-month spending in one category, converted to `currency` (display currency by default). */
export function spentThisMonth(data: AppData, category: Category, currency: CurrencyCode = data.displayCurrency, now = new Date()): number {
  return data.transactions
    .filter((t) => isSpending(t) && t.category === category && inMonth(t, now))
    .reduce((s, t) => s + convert(data.rates, t.amount, t.currency, currency), 0)
}

/** Current-month spending per category, highest first, in the display currency. */
export function monthSpendingByCategory(data: AppData, now = new Date()): { category: Category; amount: number }[] {
  const totals = new Map<Category, number>()
  for (const t of data.transactions) {
    if (!isSpending(t) || !inMonth(t, now)) continue
    totals.set(t.category, (totals.get(t.category) ?? 0) + inDisplay(data, t.amount, t.currency))
  }
  return [...totals.entries()].map(([category, amount]) => ({ category, amount })).sort((a, b) => b.amount - a.amount)
}

/** Spending per day for the last `lastDays` days including today, oldest first, zero-filled. */
export function dailyExpenses(data: AppData, lastDays: number, now = new Date()): DailyAmount[] {
  const today = startOfDay(now)
  const series: DailyAmount[] = []
  const parsed = data.transactions.filter(isSpending).map((t) => ({ t, d: parseISO(t.date) }))
  for (let offset = lastDays - 1; offset >= 0; offset--) {
    const day = addDays(today, -offset)
    const amount = parsed
      .filter(({ d }) => isSameDay(d, day))
      .reduce((s, { t }) => s + inDisplay(data, t.amount, t.currency), 0)
    series.push({ date: day, amount })
  }
  return series
}

export function budgetStatus(data: AppData, budget: Budget, now = new Date()): BudgetStatus {
  const spent = spentThisMonth(data, budget.category, budget.currency, now)
  const limit = budget.limit
  return {
    spent,
    limit,
    remaining: Math.max(0, limit - spent),
    fraction: limit > 0 ? spent / limit : 0,
    isOver: spent > limit,
  }
}

export function unbudgetedCategories(data: AppData): Category[] {
  const used = new Set(data.budgets.map((b) => b.category))
  return expenseCategories.filter((c) => !used.has(c))
}

export function sortTransactions(list: Transaction[]): Transaction[] {
  return [...list].sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : 0))
}

/** The user's own order first; accounts never placed by hand follow, by name. */
export function sortAccounts(list: Account[]): Account[] {
  return [...list].sort((a, b) => {
    if (a.order != null && b.order != null && a.order !== b.order) return a.order - b.order
    if (a.order != null && b.order == null) return -1
    if (a.order == null && b.order != null) return 1
    return a.name.localeCompare(b.name, undefined, { sensitivity: 'base' })
  })
}

/** Moves an account one step up (-1) or down (+1) and numbers every account 0…n so the order sticks. */
export function moveAccount(list: Account[], id: string, step: -1 | 1): Account[] {
  const sorted = sortAccounts(list)
  const i = sorted.findIndex((a) => a.id === id)
  const j = i + step
  if (i < 0 || j < 0 || j >= sorted.length) return sorted
  ;[sorted[i], sorted[j]] = [sorted[j], sorted[i]]
  return sorted.map((a, order) => ({ ...a, order }))
}

/** Where a new account goes: last, once the user has ordered their accounts by hand. */
export function nextAccountOrder(list: Account[]): number | undefined {
  const orders = list.map((a) => a.order).filter((o): o is number => o != null)
  return orders.length ? Math.max(...orders) + 1 : undefined
}

/**
 * The user's most-used categories for a form kind, most frequent first (ties: most recently used first),
 * padded with the default order so there are always `limit` of them when that many exist.
 * Expense counts spending (debt payments included); income counts income and loans received.
 */
export function frequentCategories(transactions: Transaction[], kind: 'income' | 'expense', allowed: Category[], limit = 5): Category[] {
  const stats = new Map<Category, { count: number; last: number }>()
  for (const t of transactions) {
    const matches = kind === 'expense' ? isSpending(t) : t.kind === 'income' || isLoanReceived(t)
    if (!matches || !allowed.includes(t.category)) continue
    const time = parseISO(t.date).getTime()
    const s = stats.get(t.category)
    if (s) { s.count += 1; s.last = Math.max(s.last, time) } else stats.set(t.category, { count: 1, last: time })
  }
  const used = [...stats.entries()]
    .sort((a, b) => b[1].count - a[1].count || b[1].last - a[1].last)
    .map(([c]) => c)
  const defaults = (kind === 'income' ? incomeCategories : expenseCategories).filter((c) => allowed.includes(c) && !used.includes(c))
  return [...used, ...defaults].slice(0, limit)
}

/**
 * Account ids by how often transactions use them (as the account, or either end of a transfer, debt payment or
 * loan), most used first; ties go to the most recently used, then to the order given. Unused accounts follow.
 * `roles` narrows what counts: e.g. only `fromAccountID` to rank where transfers usually start.
 */
export type AccountRole = 'accountID' | 'fromAccountID' | 'toAccountID'
export function frequentAccounts(transactions: Transaction[], accountIDs: string[], roles: AccountRole[] = ['accountID', 'fromAccountID', 'toAccountID']): string[] {
  const stats = new Map<string, { count: number; last: number }>()
  const bump = (id: string | undefined, time: number) => {
    if (!id || !accountIDs.includes(id)) return
    const s = stats.get(id)
    if (s) { s.count += 1; s.last = Math.max(s.last, time) } else stats.set(id, { count: 1, last: time })
  }
  for (const tx of transactions) {
    const time = parseISO(tx.date).getTime()
    for (const role of roles) bump(tx[role], time)
  }
  return [...accountIDs].sort((a, b) => {
    const sa = stats.get(a), sb = stats.get(b)
    if (sa && sb) return sb.count - sa.count || sb.last - sa.last || accountIDs.indexOf(a) - accountIDs.indexOf(b)
    if (sa) return -1
    if (sb) return 1
    return accountIDs.indexOf(a) - accountIDs.indexOf(b)
  })
}
