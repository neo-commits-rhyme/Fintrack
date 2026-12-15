import { afterEach, describe, expect, it } from 'vitest'
import { emptyData, excelDay, readXlsxRows, writeXlsx, type AppData } from '../core'
import { setLanguage } from '../i18n'
import { buildSheets, exportFileName, sheetAsText } from './workbook'

afterEach(() => setLanguage('en'))

const now = new Date(2026, 11, 15, 12)
const at = (d: number) => new Date(2026, 11, d, 23, 30).toISOString()

function sample(): AppData {
  const account = { icon: 'wallet', openingBalance: 0, includeInTotal: true } as const
  return {
    ...emptyData(),
    displayCurrency: 'UZS',
    accounts: [
      { ...account, id: 'cash', name: 'Cash & <co>', currency: 'UZS', kind: 'regular' },
      { ...account, id: 'visa', name: 'Visa', currency: 'USD', kind: 'regular' },
      { ...account, id: 'loan', name: 'Loan', currency: 'UZS', kind: 'debt', openingBalance: -900, includeInTotal: false },
    ],
    transactions: [
      { id: '1', title: 'Groceries', amount: 25000, currency: 'UZS', category: 'groceries', kind: 'expense', date: at(1), note: '', accountID: 'cash' },
      { id: '2', title: '=1+1', amount: 5.5, currency: 'USD', category: 'gifts', kind: 'income', date: at(3), note: 'line\u0007 two', accountID: 'visa' },
      { id: '3', title: 'Loan payment', amount: 300, currency: 'UZS', category: 'debtPayment', kind: 'transfer', date: at(2), note: '', fromAccountID: 'cash', toAccountID: 'loan' },
    ],
  }
}

describe('Excel export', () => {
  it('round-trips through the reader, newest first', async () => {
    const rows = await readXlsxRows(writeXlsx(buildSheets(sample(), now)))
    expect(rows[0].slice(0, 5)).toEqual(['Date', 'Kind', 'Category', 'Note', 'Amount'])
    expect(rows.slice(1).map((r) => r[3] ?? '')).toEqual(['=1+1', 'Loan payment', ''])
    expect(Number(rows[1][4])).toBe(5.5)
    expect(rows[3][7]).toBe('Cash & <co>')
    expect(rows[1][11]).toBe('line two')
  })

  it('counts debt payments as expenses and names both ends', () => {
    const [tx] = buildSheets(sample(), now)
    expect(tx.rows[1].slice(1, 3)).toEqual(['Expense', 'Debt payment'])
    expect(tx.rows[1].slice(7, 9)).toEqual(['Cash & <co>', 'Loan'])
  })

  it('uses the local calendar day, even late in the evening', () => {
    expect(excelDay(new Date(2026, 11, 1, 23, 30))).toBe(excelDay(new Date(2026, 11, 1)))
    expect(excelDay(new Date(2024, 0, 1))).toBe(45292)
  })

  it('exports balances and works with no data', async () => {
    const accounts = buildSheets(sample(), now)[1]
    expect(accounts.rows.map((r) => r[2])).toEqual([-25300, 5.5, -600])
    expect(accounts.rows[2][5]).toBe('No')
    expect(await readXlsxRows(writeXlsx(buildSheets(emptyData(), now)))).toHaveLength(1)
  })

  it('follows the interface language', () => {
    setLanguage('ru')
    const [tx] = buildSheets(sample(), now)
    expect(tx.name).toBe('Операции')
    expect(tx.rows[2][2]).toBe('Продукты')
    expect(tx.rows[2][3]).toBeNull()
  })

  it('copies as a pasteable table without live formulas', () => {
    const lines = sheetAsText(buildSheets(sample(), now)[0]).split('\n')
    expect(lines).toHaveLength(4)
    expect(lines[1].split('\t')[3]).toBe("'=1+1")
    expect(exportFileName('xlsx', now)).toBe('Fintrack 2026-12-15.xlsx')
  })
})
