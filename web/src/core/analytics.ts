import { convert, type CurrencyCode } from './currency'
import { expenseCategories, incomeCategories, type Category } from './category'
import {
  isDebtPayment, isLoanReceived, isSpending, signedAmount, type Account, type AppData, type Budget, type Goal, type Transaction,
} from './models'
import { addDays, daysBetween, isSameDay, isSameMonth, parseISO, startOfDay, startOfMonth } from './dates'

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

/**
 * The opening balance that makes an account show `current` today, given the transactions already linked to it.
 * Editing an account asks for the balance the user sees in their bank, not the one from the day it was added.
 */
export function openingBalanceFor(data: AppData, account: Account, current: number, currency: CurrencyCode = account.currency): number {
  const activity = balanceOf(data, { ...account, currency, openingBalance: 0 })
  return current - activity
}

export interface AccountsOverview {
  /** Every regular account you hold yourself, counted in the total or not. */
  assets: number
  /** What other people owe you (lent accounts). */
  lent: number
  /** Every debt account, as a positive amount owed. */
  debts: number
  net: number
  counted: number
  total: number
}

/** What the user has and owes across every account, in the display currency. */
export function accountsOverview(data: AppData): AccountsOverview {
  let assets = 0
  let lent = 0
  let debts = 0
  for (const a of data.accounts) {
    const value = inDisplay(data, balanceOf(data, a), a.currency)
    if (a.kind === 'debt') debts -= value
    else if (a.lent) lent += value
    else assets += value
  }
  const open = data.accounts.filter((a) => !a.closed)
  return { assets, lent, debts, net: assets + lent - debts, counted: open.filter((a) => a.includeInTotal).length, total: open.length }
}

export interface DebtProgress { borrowed: number; remaining: number; paid: number; fraction: number }

/** How far a debt is paid down, in its own currency: everything ever borrowed on it against what is still owed. */
export function debtProgress(data: AppData, account: Account): DebtProgress {
  let borrowed = Math.max(0, -account.openingBalance)
  for (const t of data.transactions) {
    if (t.kind === 'transfer' && t.fromAccountID === account.id) borrowed += convert(data.rates, t.amount, t.currency, account.currency)
  }
  const remaining = Math.max(0, -balanceOf(data, account))
  const paid = Math.max(0, borrowed - remaining)
  return { borrowed, remaining, paid, fraction: borrowed > 0 ? Math.min(1, paid / borrowed) : 0 }
}

/**
 * The next instalment on a debt that has a monthly payment and/or a due day: how much (never more than is owed;
 * null when no monthly amount was set) and by when (null without a due day). Once this period's instalment is
 * paid, it moves to the next month. Null when nothing is owed or no schedule was set.
 */
export function nextDebtPayment(data: AppData, account: Account, now = new Date()): { amount: number | null; date: Date | null } | null {
  const remaining = Math.max(0, -balanceOf(data, account))
  const monthly = account.monthlyPayment && account.monthlyPayment > 0 ? account.monthlyPayment : 0
  const dueDay = account.dueDay
  if (remaining <= 0 || (!monthly && !dueDay)) return null
  const amount = monthly ? Math.min(monthly, remaining) : null
  if (!dueDay) return { amount, date: null }
  const today = startOfDay(now)
  // The 31st in a 30-day month means its last day.
  const onDay = (year: number, month: number) => new Date(year, month, Math.min(dueDay, new Date(year, month + 1, 0).getDate()))
  let due = onDay(today.getFullYear(), today.getMonth())
  if (due < today) due = onDay(today.getFullYear(), today.getMonth() + 1)
  if (monthly) {
    const previous = onDay(due.getFullYear(), due.getMonth() - 1)
    const paid = data.transactions
      .filter((t) => t.kind === 'transfer' && t.toAccountID === account.id && startOfDay(parseISO(t.date)) > previous)
      .reduce((sum, t) => sum + convert(data.rates, t.amount, t.currency, account.currency), 0)
    if (paid >= monthly - 0.005) due = onDay(due.getFullYear(), due.getMonth() + 1)
  }
  return { amount, date: due }
}

/** A goal with its progress as of now: a linked goal follows its account's balance, any other keeps what was entered. */
export function liveGoal(data: AppData, goal: Goal): Goal {
  const account = findAccount(data, goal.accountID)
  if (!account) return goal
  return { ...goal, saved: Math.max(0, convert(data.rates, balanceOf(data, account), account.currency, goal.currency)) }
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

const debtShares = new WeakMap<AppData, Map<string, number>>()

/**
 * For every debt payment, the share (0…1) that counts as spending.
 *
 * Money borrowed inside the app arrives on an account, and what it buys is recorded as expenses. Paying that loan
 * back is therefore not spending a second time: repayments are neutral until they cover what was borrowed from that
 * debt. Anything beyond it (interest, or a debt that already existed when the account was added) is spending.
 * Loans and payments without a debt account are matched with each other.
 */
function debtPaymentShares(data: AppData): Map<string, number> {
  const cached = debtShares.get(data)
  if (cached) return cached
  const shares = new Map<string, number>()
  const rows = data.transactions
    .filter((t) => isDebtPayment(t) || isLoanReceived(t))
    // Oldest first; a loan and a payment at the same moment settle in that order.
    .sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : Number(isDebtPayment(a)) - Number(isDebtPayment(b))))
  const borrowed = new Map<string, number>()
  for (const t of rows) {
    if (isLoanReceived(t)) {
      const key = t.fromAccountID ?? ''
      borrowed.set(key, (borrowed.get(key) ?? 0) + inDisplay(data, t.amount, t.currency))
      continue
    }
    const key = t.toAccountID ?? ''
    const paid = t.toAmount != null && t.toCurrency ? inDisplay(data, t.toAmount, t.toCurrency) : inDisplay(data, t.amount, t.currency)
    const open = borrowed.get(key) ?? 0
    const neutral = Math.min(paid, open)
    borrowed.set(key, open - neutral)
    const share = paid > 0 ? (paid - neutral) / paid : 1
    shares.set(t.id, share < 1e-9 ? 0 : share)
  }
  debtShares.set(data, shares)
  return shares
}

/** How much of a transaction counts as spending, in its own currency: expenses in full, debt payments per `debtPaymentShares`. */
export function spendingAmount(data: AppData, t: Transaction): number {
  if (t.kind === 'expense') return t.amount
  if (isDebtPayment(t)) return t.amount * (debtPaymentShares(data).get(t.id) ?? 1)
  return 0
}

/** This month's loan repayments that are not counted as spending (see `debtPaymentShares`), in the display currency. */
export function monthDebtRepaid(data: AppData, now = new Date()): number {
  return data.transactions
    .filter((t) => isDebtPayment(t) && inMonth(t, now))
    .reduce((s, t) => s + inDisplay(data, t.amount - spendingAmount(data, t), t.currency), 0)
}

/** Whether a transaction matches what the user typed: its text, the extra labels given (category, accounts), or its amount. */
export function transactionMatches(tx: Transaction, query: string, labels: string[] = []): boolean {
  const q = query.trim().toLocaleLowerCase()
  if (!q) return true
  if ([tx.title, tx.note, ...labels].some((s) => s.toLocaleLowerCase().includes(q))) return true
  // "67000", "67 000" and "67,000" all find 67,000; typing more digits narrows it down.
  const digits = q.replace(/[\s,\u00a0\u202f'’]/g, '')
  if (!/^\d+(\.\d*)?$/.test(digits)) return false
  return [tx.amount, tx.toAmount].some((a) => a != null && String(a).startsWith(digits))
}

export function monthIncome(data: AppData, now = new Date()): number {
  return data.transactions
    .filter((t) => t.kind === 'income' && inMonth(t, now))
    .reduce((s, t) => s + inDisplay(data, t.amount, t.currency), 0)
}

export function monthExpense(data: AppData, now = new Date()): number {
  return data.transactions
    .filter((t) => isSpending(t) && inMonth(t, now))
    .reduce((s, t) => s + inDisplay(data, spendingAmount(data, t), t.currency), 0)
}

/** Current-month spending in one category, converted to `currency` (display currency by default). */
export function spentThisMonth(data: AppData, category: Category, currency: CurrencyCode = data.displayCurrency, now = new Date()): number {
  return data.transactions
    .filter((t) => isSpending(t) && t.category === category && inMonth(t, now))
    .reduce((s, t) => s + convert(data.rates, spendingAmount(data, t), t.currency, currency), 0)
}

/** Current-month spending per category, highest first, in the display currency. */
export function monthSpendingByCategory(data: AppData, now = new Date()): { category: Category; amount: number }[] {
  const totals = new Map<Category, number>()
  for (const t of data.transactions) {
    if (!isSpending(t) || !inMonth(t, now)) continue
    const amount = spendingAmount(data, t)
    if (amount > 0) totals.set(t.category, (totals.get(t.category) ?? 0) + inDisplay(data, amount, t.currency))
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
      .reduce((s, { t }) => s + inDisplay(data, spendingAmount(data, t), t.currency), 0)
    series.push({ date: day, amount })
  }
  return series
}

/** How many days of spending history a chart should show: back to the first spending, between `min` and `max`. */
export function spendingHistoryDays(data: AppData, now = new Date(), min = 7, max = 30): number {
  let first: Date | null = null
  for (const t of data.transactions) {
    if (!isSpending(t)) continue
    const d = parseISO(t.date)
    if (!first || d < first) first = d
  }
  if (!first) return min
  return Math.min(max, Math.max(min, daysBetween(first, now) + 1))
}

/**
 * Where a chart's scale should stop when one value dwarfs the rest: the second-largest value, so the others
 * stay readable and the giant is drawn cut off. Null when nothing stands out that far (more than 3× the next).
 */
export function outlierCap(values: number[]): number | null {
  const sorted = values.filter((v) => v > 0).sort((a, b) => b - a)
  if (sorted.length < 3) return null
  return sorted[0] > 3 * sorted[1] ? sorted[1] : null
}

/** The calendar months that have transactions, newest first, each as its first day. */
export function transactionMonths(transactions: Transaction[]): Date[] {
  const seen = new Map<string, Date>()
  for (const t of transactions) {
    const m = startOfMonth(parseISO(t.date))
    seen.set(`${m.getFullYear()}-${m.getMonth()}`, m)
  }
  return [...seen.values()].sort((a, b) => b.getTime() - a.getTime())
}

/** Whether a transaction touches an account: as its account, or as either end of a transfer, payment or loan. */
export function involvesAccount(t: Transaction, accountID: string): boolean {
  return t.accountID === accountID || t.fromAccountID === accountID || t.toAccountID === accountID
}

/** An entry the user keeps making: same kind, category, amount, account and note. */
export interface EntryTemplate {
  kind: 'income' | 'expense'
  category: Category
  amount: number
  currency: CurrencyCode
  accountID?: string
  /** The note, or the category's stored name when the entry has none. */
  title: string
  count: number
}

/**
 * The plain income and expense entries made at least twice in the last `days` days with the same category,
 * amount, account and note: most repeated first, ties to the most recent. For one-tap repeats.
 */
export function frequentEntries(data: AppData, limit = 3, now = new Date(), days = 90): EntryTemplate[] {
  const since = addDays(startOfDay(now), -days).getTime()
  const usable = new Set(data.accounts.filter((a) => !a.closed).map((a) => a.id))
  const groups = new Map<string, { entry: EntryTemplate; last: number }>()
  for (const t of data.transactions) {
    if (t.kind !== 'income' && t.kind !== 'expense') continue
    const time = parseISO(t.date).getTime()
    if (time < since) continue
    const accountID = t.accountID && usable.has(t.accountID) ? t.accountID : undefined
    const key = [t.kind, t.category, t.amount, t.currency, accountID ?? '', t.title].join('|')
    const g = groups.get(key)
    if (g) { g.entry.count += 1; g.last = Math.max(g.last, time) }
    else groups.set(key, { entry: { kind: t.kind, category: t.category, amount: t.amount, currency: t.currency, accountID, title: t.title, count: 1 }, last: time })
  }
  return [...groups.values()]
    .filter((g) => g.entry.count >= 2)
    .sort((a, b) => b.entry.count - a.entry.count || b.last - a.last)
    .slice(0, limit)
    .map((g) => g.entry)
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

/** This month's spending in categories that have no budget, highest first, in the display currency. */
export function unbudgetedSpending(data: AppData, now = new Date()): { category: Category; amount: number }[] {
  const budgeted = new Set(data.budgets.map((b) => b.category))
  return monthSpendingByCategory(data, now).filter((row) => !budgeted.has(row.category) && row.amount > 0)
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
