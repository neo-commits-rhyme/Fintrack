/** Turns the app's data into readable spreadsheet tables, in the interface language. The Mac app's Workbook.swift mirrors this. */
import {
  balanceOf, currencyMeta, categoryMeta, excelDay, inDisplay, liveGoal, parseISO, spendingAmount, spentThisMonth, toDateInputValue,
  type AppData, type Cell, type CurrencyCode, type Sheet, type Transaction,
} from '../core'
import { t } from '../i18n'
import { categoryLabel } from '../i18n/labels'

/** Rounded to the currency's precision, so converted amounts don't carry float noise into the sheet. */
function round(amount: number, currency: CurrencyCode): number {
  const scale = 10 ** currencyMeta[currency].fractionDigits
  return Math.round(amount * scale) / scale
}

/** Debt payments are stored as transfers; the sheet calls one an expense when the app counts it as spending. */
function kindLabel(data: AppData, tx: Transaction): string {
  if (tx.kind === 'income') return t('Income')
  return spendingAmount(data, tx) > 0 ? t('Expense') : t('Transfer')
}

export function buildSheets(data: AppData, now = new Date()): Sheet[] {
  const dc = data.displayCurrency
  const accountName = (id?: string, stored?: string) => data.accounts.find((a) => a.id === id)?.name ?? stored ?? null
  const transactions = [...data.transactions].sort((a, b) => parseISO(b.date).getTime() - parseISO(a.date).getTime())
  return [
    {
      name: t('Transactions'),
      header: [t('Date'), t('Kind'), t('Category'), t('Note'), t('Amount'), t('Currency'), t('Amount in {currency}', { currency: dc }),
        t('Account'), t('To account'), t('Amount received'), t('Received in'), t('Details')],
      widths: [12, 12, 20, 30, 16, 10, 18, 20, 20, 18, 20, 30],
      rows: transactions.map((tx): Cell[] => [
        parseISO(tx.date), kindLabel(data, tx), categoryLabel(tx.category),
        tx.title === categoryMeta[tx.category].title ? null : tx.title,
        tx.amount, tx.currency, round(inDisplay(data, tx.amount, tx.currency), dc),
        tx.kind === 'transfer' ? accountName(tx.fromAccountID, tx.fromAccount) : accountName(tx.accountID),
        tx.kind === 'transfer' ? accountName(tx.toAccountID, tx.toAccount) : null,
        tx.toAmount ?? null, tx.toAmount != null ? tx.toCurrency ?? null : null, tx.note || null,
      ]),
    },
    {
      name: t('Accounts'),
      header: [t('Name'), t('Kind'), t('Current balance'), t('Currency'), t('Amount in {currency}', { currency: dc }), t('Count in total')],
      widths: [24, 14, 18, 10, 18, 18],
      rows: data.accounts.map((a): Cell[] => {
        const balance = balanceOf(data, a)
        return [a.name, a.kind === 'debt' ? t('Debt') : a.lent ? t('Lent') : t('Regular'), round(balance, a.currency), a.currency,
          round(inDisplay(data, balance, a.currency), dc), a.includeInTotal ? t('Yes') : t('No')]
      }),
    },
    {
      name: t('Budgets'),
      header: [t('Category'), t('Monthly limit'), t('Spent this month'), t('Currency')],
      widths: [24, 18, 18, 10],
      rows: data.budgets.map((b): Cell[] => [categoryLabel(b.category), b.limit, round(spentThisMonth(data, b.category, b.currency, now), b.currency), b.currency]),
    },
    {
      name: t('Goals'),
      header: [t('Name'), t('Target'), t('Saved so far'), t('Currency'), t('Deadline')],
      widths: [28, 18, 18, 10, 14],
      rows: data.goals.map((g) => liveGoal(data, g)).map((g): Cell[] => [g.name, g.target, round(g.saved, g.currency), g.currency, g.deadline ? parseISO(g.deadline) : null]),
    },
  ]
}

/** "Fintrack 2026-12-15.xlsx" */
export function exportFileName(extension: string, now = new Date()): string {
  return `Fintrack ${toDateInputValue(now)}.${extension}`
}

/** One sheet as tab-separated text, which Excel and Google Sheets paste as a table. */
export function sheetAsText(sheet: Sheet): string {
  const cell = (c: Cell) => {
    if (c === null) return ''
    if (c instanceof Date) return Number.isNaN(excelDay(c)) ? '' : toDateInputValue(c)
    if (typeof c === 'number') return String(c)
    const s = c.replace(/[\t\r\n]+/g, ' ')
    // Pasted text can run as a formula; a leading apostrophe keeps it text.
    return /^[=+\-@]/.test(s) ? `'${s}` : s
  }
  return [sheet.header, ...sheet.rows].map((r) => r.map(cell).join('\t')).join('\n')
}
