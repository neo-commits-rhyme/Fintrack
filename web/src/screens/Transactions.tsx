import { useCallback, useId, useMemo, useRef, useState, type ChangeEvent } from 'react'
import { useStore } from '../state/store'
import {
  balanceOf, CATEGORIES, compactMoney, categoryMeta, convert, dayLabel, expenseCategories, frequentAccounts, frequentCategories, frequentEntries, inDisplay, incomeCategories,
  involvesAccount, isDebtPayment, isEveryday, isLoanReceived, isSameDay, isSpending, money, monthExpense, monthIncome, monthName, newID, parseISO, signedAmount, spendingAmount,
  startOfDay, startOfMonth, transactionMatches, transactionMonths,
  toISO, toDateInputValue, parseStatement, readXlsxRows, StatementFormatError, XlsxError,
  type Account, type Category, type CurrencyCode, type EntryTemplate, type StatementRow, type Transaction, type TransactionKind,
} from '../core'
import {
  accountTint, AccountPicker, AmountInput, Button, Card, CategoryBadge, CategoryChips, iconName, ConfirmDialog, CurrencySelect, DayPicker, EmptyState, Field, Icon, Page,
  Segmented, Select, Sheet, Switch, TextInput,
} from '../ui'
import type { AccountChoice } from '../ui'
import { displayAmount, signedDisplay } from './Dashboard'
import { ImportStatementSheet } from './ImportStatement'
import { t } from '../i18n'
import { categoryLabel, transactionTitle } from '../i18n/labels'

// ---------- Shared helpers ----------

/** "Today"/"Yesterday" read mid-sentence in lower case; dates stay as they are. */
const relativeDay = (label: string) => (label === t('Today') || label === t('Yesterday') ? label.toLocaleLowerCase() : label)

const isMac = typeof navigator !== 'undefined' && /Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent)
const shortcutLabel = isMac ? '⌘N' : 'Ctrl+N'

/** Amounts must be finite, above zero and below 1e15 (beyond that doubles lose cents). */
export function amountError(amount: number | null, text: string): string | undefined {
  if (amount === null) return text.trim() ? t('Enter a number, like 125,000.') : undefined
  if (!Number.isFinite(amount) || amount <= 0) return t('Enter an amount greater than zero.')
  if (amount >= 1e15) return t('That amount is too large.')
  return undefined
}

function isValidAmount(amount: number | null): amount is number {
  return amount !== null && Number.isFinite(amount) && amount > 0 && amount < 1e15
}

/** Each opening bumps `key`, so the sheet remounts with fresh state; closing keeps it mounted so focus returns. */
export function useSheetSession<T>() {
  const [s, setS] = useState<{ open: boolean; item: T | null; key: number }>({ open: false, item: null, key: 0 })
  const show = useCallback((item: T | null) => setS((p) => ({ open: true, item, key: p.key + 1 })), [])
  const hide = useCallback(() => setS((p) => ({ ...p, open: false })), [])
  return { ...s, show, hide }
}

type KindFilter = 'all' | 'income' | 'expense' | 'transfers'

const kindFilterOptions: { value: KindFilter; label: string }[] = [
  { value: 'all', label: 'All' },
  { value: 'income', label: 'Income' },
  { value: 'expense', label: 'Expense' },
  { value: 'transfers', label: 'Transfers' },
]

/** Debt payments live under BOTH Expense (spending to the user) and Transfers (their ledger form). */
function kindMatches(filter: KindFilter, tx: Transaction): boolean {
  switch (filter) {
    case 'all': return true
    case 'income': return tx.kind === 'income' || isLoanReceived(tx)
    case 'expense': return isSpending(tx)
    case 'transfers': return tx.kind === 'transfer'
  }
}

// ---------- Screen ----------

/** `#/transactions?account=<id>` opens the list already narrowed to one account (from an account card). */
function accountFromHash(): string {
  return new URLSearchParams(location.hash.split('?')[1] ?? '').get('account') ?? ''
}

const sameMonth = (a: Date, b: Date) => a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth()

export function TransactionsScreen() {
  const { data, now, deleteTransaction, requestNewTransaction } = useStore()
  const dc = data.displayCurrency
  const [search, setSearch] = useState('')
  const [kindFilter, setKindFilter] = useState<KindFilter>('all')
  const [categoryFilter, setCategoryFilter] = useState<Category | ''>('')
  const [accountFilter, setAccountFilter] = useState(accountFromHash)
  const [filtersOpen, setFiltersOpen] = useState(false)
  /** The month on screen; null follows the latest month that has something to show. */
  const [pickedMonth, setPickedMonth] = useState<Date | null>(null)
  const filtersId = useId()
  const editor = useSheetSession<Transaction>()
  const importer = useSheetSession<StatementRow[]>()
  const fileInput = useRef<HTMLInputElement>(null)
  const [importError, setImportError] = useState<string | null>(null)
  const [importedCount, setImportedCount] = useState<number | null>(null)
  const [pendingDeletion, setPendingDeletion] = useState<Transaction | null>(null)

  const onStatementPicked = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0]
    e.target.value = '' // so picking the same file again still fires
    if (!file) return
    setImportError(null)
    setImportedCount(null)
    try {
      const rows = parseStatement(await readXlsxRows(new Uint8Array(await file.arrayBuffer())))
      if (rows.length === 0) throw new StatementFormatError(t('This statement has no transactions in it.'))
      importer.show(rows)
    } catch (err) {
      setImportError(err instanceof XlsxError || err instanceof StatementFormatError ? t(err.message) : t('That file couldn’t be read.'))
    }
  }

  // A changed filter goes back to the latest month that has something to show.
  const pickKind = (v: KindFilter) => { setKindFilter(v); setPickedMonth(null) }
  const pickCategory = (v: Category | '') => { setCategoryFilter(v); setPickedMonth(null) }
  const pickAccount = (v: string) => {
    setAccountFilter(v)
    setPickedMonth(null)
    // Drop the account from the address, so going back and forth doesn't bring the filter back.
    if (location.hash.includes('?')) history.replaceState(null, '', '#/transactions')
  }
  const clearFilters = () => { setSearch(''); pickKind('all'); pickCategory(''); pickAccount('') }

  const count = data.transactions.length
  const account = data.accounts.find((a) => a.id === accountFilter)
  const searching = search.trim() !== ''
  const activeFilters = (kindFilter !== 'all' ? 1 : 0) + (categoryFilter ? 1 : 0) + (account ? 1 : 0)

  /** Everything the search and filters let through, in every month. */
  const matching = useMemo(() => {
    const names = new Map(data.accounts.map((a) => [a.id, a.name]))
    const name = (id?: string, stored?: string) => (id ? names.get(id) : undefined) ?? stored ?? ''
    return data.transactions.filter((tx) => {
      if (!kindMatches(kindFilter, tx)) return false
      if (categoryFilter && tx.category !== categoryFilter) return false
      if (account && !involvesAccount(tx, account.id)) return false
      // Also found by category and by the accounts involved, so "cash" or "uzum" lists what touched that account.
      return transactionMatches(tx, search, [
        categoryLabel(tx.category), name(tx.accountID), name(tx.fromAccountID, tx.fromAccount), name(tx.toAccountID, tx.toAccount),
      ])
    })
  }, [data.transactions, data.accounts, search, kindFilter, categoryFilter, account])

  // One month at a time; a search looks through all of them.
  const thisMonth = startOfMonth(now)
  const months = useMemo(() => transactionMonths(matching), [matching])
  const month = pickedMonth ?? months.find((m) => m <= thisMonth) ?? months[months.length - 1] ?? thisMonth
  const stops = useMemo(() => {
    const all = new Map([...months, thisMonth, month].map((m) => [m.getTime(), m]))
    return [...all.values()].sort((a, b) => a.getTime() - b.getTime())
  }, [months, thisMonth.getTime(), month.getTime()]) // eslint-disable-line react-hooks/exhaustive-deps
  const at = stops.findIndex((m) => sameMonth(m, month))
  const earlier = stops[at - 1]
  const later = stops[at + 1]
  const shown = useMemo(
    () => (searching ? matching : matching.filter((tx) => sameMonth(parseISO(tx.date), month))),
    [matching, searching, month.getTime()], // eslint-disable-line react-hooks/exhaustive-deps
  )

  /** Bucketed by local calendar day, newest day first; store order (newest first) kept inside each day. */
  const groups = useMemo(() => {
    const map = new Map<string, { day: Date; items: Transaction[] }>()
    for (const tx of shown) {
      const day = startOfDay(parseISO(tx.date))
      const key = toDateInputValue(day)
      const g = map.get(key)
      if (g) g.items.push(tx)
      else map.set(key, { day, items: [tx] })
    }
    return [...map.values()].sort((a, b) => b.day.getTime() - a.day.getTime())
  }, [shown])

  const signed = (amount: number) => (amount > 0 ? `+${money(amount, dc)}` : money(amount, dc))
  // Debt payments are net-worth neutral; the part that counts as spending is money out.
  // Looking at one account, the totals are what went into and out of that account, transfers included.
  const worth = (tx: Transaction) => {
    if (!account) return inDisplay(data, isDebtPayment(tx) ? -spendingAmount(data, tx) : signedAmount(tx), tx.currency)
    if (tx.kind !== 'transfer') return inDisplay(data, signedAmount(tx), tx.currency)
    const arrived = tx.toAccountID === account.id ? (tx.toAmount != null && tx.toCurrency ? inDisplay(data, tx.toAmount, tx.toCurrency) : inDisplay(data, tx.amount, tx.currency)) : 0
    const left = tx.fromAccountID === account.id ? inDisplay(data, tx.amount, tx.currency) : 0
    return arrived - left
  }
  const total = (items: Transaction[]) => items.reduce((sum, tx) => sum + worth(tx), 0)

  const monthTitle = `${monthName(month)} ${month.getFullYear()}`
  // Unfiltered, the month's own bottom line; filtered, how much of it is on screen.
  const summary = searching || activeFilters > 0
    ? `${t('{n} transaction|{n} transactions', { n: shown.length })} · ${signed(total(shown))}`
    : t('{amount} net', { amount: signed(monthIncome(data, month) - monthExpense(data, month)) })

  const chips = [
    ...(kindFilter !== 'all' ? [{ key: 'kind', label: t(kindFilterOptions.find((o) => o.value === kindFilter)!.label), clear: () => pickKind('all') }] : []),
    ...(categoryFilter ? [{ key: 'category', label: categoryLabel(categoryFilter), clear: () => pickCategory('') }] : []),
    ...(account ? [{ key: 'account', label: account.name, clear: () => pickAccount('') }] : []),
  ]

  return (
    <Page
      title={t('Monitoring')}
      actions={
        <>
        <input ref={fileInput} type="file" hidden accept=".xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" onChange={onStatementPicked} />
        <Button icon="upload" onClick={() => fileInput.current?.click()}>{t('Import…')}</Button>
        <Button variant="primary" icon="plus" className="wide-only" onClick={() => requestNewTransaction(true)} aria-keyshortcuts={isMac ? 'Meta+N' : 'Control+N'} title={t('Add transaction ({shortcut})', { shortcut: shortcutLabel })}>
          {t('Add transaction')}
        </Button>
        </>
      }
    >
      {importError && (
        <div className="banner" role="alert">
          <Icon name="alert-circle" size={16} />
          <span className="grow">{importError}</span>
          <Button size="sm" onClick={() => setImportError(null)}>{t('Dismiss')}</Button>
        </div>
      )}
      {importedCount !== null && (
        <div className="banner banner-neutral" role="status">
          <Icon name="check" size={16} />
          <span className="grow">{t('Imported {n} transaction.|Imported {n} transactions.', { n: importedCount })}</span>
          <Button size="sm" onClick={() => setImportedCount(null)}>{t('Dismiss')}</Button>
        </div>
      )}

      <Card className="card-small">
        <div className="filter-bar">
          <div className="search-field">
            <label htmlFor={`${filtersId}-search`} className="sr-only">{t('Search')}</label>
            <span className="faint" style={{ position: 'absolute', insetInlineStart: 12, top: '50%', translate: '0 -50%', display: 'flex', pointerEvents: 'none' }}>
              <Icon name="search" size={15} strokeWidth={2} />
            </span>
            <TextInput
              id={`${filtersId}-search`}
              type="search"
              enterKeyHint="search"
              value={search}
              placeholder={t('Search transactions')}
              autoComplete="off"
              onChange={(e) => setSearch(e.target.value)}
              onKeyDown={(e) => { if (e.key === 'Escape' && search) { e.preventDefault(); setSearch('') } }}
              style={{ paddingInlineStart: 34, paddingInlineEnd: search ? 42 : 12 }}
            />
            {search && (
              <Button variant="ghost" iconOnly icon="x" onClick={() => setSearch('')}
                style={{ position: 'absolute', insetInlineEnd: 2, top: '50%', translate: '0 -50%' }}>
                {t('Clear search')}
              </Button>
            )}
          </div>
          {/* Phones keep the filters folded away so the list starts on the first screen. */}
          <Button iconOnly icon="sliders" className="compact-only filter-toggle" aria-expanded={filtersOpen} aria-controls={filtersId}
            onClick={() => setFiltersOpen((v) => !v)}>
            {activeFilters > 0 ? t('Filters, {n} on', { n: activeFilters }) : t('Filters')}
            {activeFilters > 0 && <span className="filter-count" aria-hidden="true">{activeFilters}</span>}
          </Button>
        </div>
        <div id={filtersId} className="filters-panel" data-open={filtersOpen || undefined}>
          <div className="field">
            <span className="field-label" aria-hidden="true">{t('Kind')}</span>
            <Segmented label={t('Kind')} options={kindFilterOptions.map((o) => ({ ...o, label: t(o.label) }))} value={kindFilter} onChange={pickKind} />
          </div>
          <Field label={t('Category')}>
            {(id) => (
              <Select id={id} value={categoryFilter} onChange={(e) => pickCategory(e.target.value as Category | '')}>
                <option value="">{t('All categories')}</option>
                {CATEGORIES.map((c) => <option key={c} value={c}>{categoryLabel(c)}</option>)}
              </Select>
            )}
          </Field>
          {data.accounts.length > 0 && (
            <Field label={t('Account')}>
              {(id) => (
                <Select id={id} value={account?.id ?? ''} onChange={(e) => pickAccount(e.target.value)}>
                  <option value="">{t('All accounts')}</option>
                  {data.accounts.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
                </Select>
              )}
            </Field>
          )}
        </div>
        {/* Folded filters still show what they are doing. */}
        {!filtersOpen && chips.length > 0 && (
          <div className="filter-chips compact-only">
            {chips.map((c) => (
              <button key={`c-${c.key}`} type="button" className="filter-chip" onClick={c.clear} aria-label={t('Remove filter: {name}', { name: c.label })}>
                {c.label}<Icon name="x" size={14} strokeWidth={2} />
              </button>
            ))}
          </div>
        )}
      </Card>

      {count > 0 && (
        <div className="month-nav">
          <Button iconOnly icon="chevron-left" variant="ghost" disabled={searching || !earlier} onClick={() => earlier && setPickedMonth(earlier)}>{t('Earlier month')}</Button>
          <div className="month-nav-title" aria-live="polite">
            <h2>{searching ? t('All months') : monthTitle}</h2>
            <span className="caption num">{summary}</span>
          </div>
          <Button iconOnly icon="chevron-right" variant="ghost" disabled={searching || !later} onClick={() => later && setPickedMonth(later)}>{t('Later month')}</Button>
        </div>
      )}

      {groups.length === 0 ? (
        <Card>
          {count === 0
            ? <EmptyState icon="list-checks" title={t('No transactions yet')} message={t('Tap + to record your first income or expense.')} />
            : searching || activeFilters > 0 ? (
              <EmptyState icon="search" title={t('No matching transactions')}
                message={matching.length > 0 ? t('Nothing in {month} matches. Other months do.', { month: monthTitle }) : t('Try a different search, or broaden the filters.')}>
                <Button onClick={clearFilters}>{t('Clear filters')}</Button>
              </EmptyState>
            )
            : <EmptyState icon="list-checks" title={t('Nothing in {month} yet', { month: monthTitle })} message={t('Tap + to add a transaction, or go back a month.')} />}
        </Card>
      ) : (
        groups.map((g) => (
          <section key={toDateInputValue(g.day)} className="stack" aria-label={dayLabel(g.day, now)}>
            <div className="section-head day-head">
              <h3>{dayLabel(g.day, now)}</h3>
              <span className="caption num">{signed(total(g.items))}</span>
            </div>
            <Card>
              <div className="list">
                {g.items.map((tx) => (
                  <TransactionRow key={tx.id} tx={tx} onEdit={() => editor.show(tx)} />
                ))}
              </div>
            </Card>
          </section>
        ))
      )}

      {importer.key > 0 && importer.item && (
        <ImportStatementSheet key={`importer-${importer.key}`} open={importer.open} rows={importer.item} onClose={importer.hide} onImported={setImportedCount} />
      )}
      {editor.key > 0 && (
        <TransactionEditorSheet key={`editor-${editor.key}`} open={editor.open} editing={editor.item} onClose={editor.hide}
          onDelete={editor.item ? () => { const tx = editor.item; editor.hide(); setPendingDeletion(tx) } : undefined} />
      )}

      <ConfirmDialog
        open={pendingDeletion !== null}
        title={t('Delete transaction?')}
        message={pendingDeletion
          ? t('{amount} from {day} will be removed. This cannot be undone.', { amount: money(pendingDeletion.amount, pendingDeletion.currency), day: relativeDay(dayLabel(parseISO(pendingDeletion.date), now)) })
          : ''}
        confirmTitle={t('Delete')}
        onConfirm={() => { if (pendingDeletion) deleteTransaction(pendingDeletion.id) }}
        onClose={() => setPendingDeletion(null)}
      />
    </Page>
  )
}

// ---------- Row ----------

function TransactionRow({ tx, onEdit }: { tx: Transaction; onEdit: () => void }) {
  const { data } = useStore()
  const dc = data.displayCurrency
  const accountName = (id?: string) => (id ? data.accounts.find((a) => a.id === id)?.name : undefined)

  let detail: string
  if (tx.kind === 'transfer') {
    // An end whose account is gone keeps the name it had; with nothing known, only the other end is named.
    const from = accountName(tx.fromAccountID) ?? tx.fromAccount
    const to = accountName(tx.toAccountID) ?? tx.toAccount
    const received = tx.toAmount != null && tx.toCurrency ? ` · ${t('received {amount}', { amount: money(tx.toAmount, tx.toCurrency) })}` : ''
    const ends = from && to ? `${from} → ${to}` : from ? t('From {account}', { account: from }) : to ? t('To {account}', { account: to }) : t('No account linked')
    detail = `${ends}${received}`
  } else {
    // A transaction saved without a note is titled after its category; don't say it twice.
    const parts = tx.title === categoryMeta[tx.category].title ? [] : [categoryLabel(tx.category)]
    const acc = accountName(tx.accountID)
    if (acc) parts.push(acc)
    detail = parts.join(' · ')
  }
  if (tx.note) detail = detail ? `${detail} · ${tx.note}` : tx.note

  const { text, tone } = signedDisplay(data, tx, money(displayAmount(data, tx), dc))

  // The whole row opens the editor (Delete lives there), so the name gets the row's full width.
  return (
    <button type="button" className="list-row row-button" onClick={onEdit}>
      <CategoryBadge category={tx.category} size={38} />
      <span className="row-main row-grid">
        <span className="row-title clamp-2" style={{ gridArea: 'title' }}>{transactionTitle(tx)}</span>
        <span className={`row-value num ${tone}`} style={{ gridArea: 'value' }}>{text}</span>
        {/* Two lines before it is cut, so both ends of a transfer can be read without opening it. */}
        <span className="row-detail clamp-2" style={{ gridArea: 'detail' }}>{detail}</span>
        {tx.currency !== dc && <span className="row-detail num row-foreign" style={{ gridArea: 'foreign' }}>{money(tx.amount, tx.currency)}</span>}
      </span>
    </button>
  )
}

// ---------- Add / Edit sheet ----------

const NEW = '__new__'

const kindOptions: { value: TransactionKind; label: string; tone?: 'income' | 'expense' }[] = [
  { value: 'income', label: 'Income', tone: 'income' },
  { value: 'expense', label: 'Expense', tone: 'expense' },
  { value: 'transfer', label: 'Transfer' },
]

interface Initial {
  kind: TransactionKind
  category: Category
  accountID: string
  fromAccountID: string
  toAccountID: string
  debtAccountID: string
}

function initialState(tx: Transaction | null, accounts: Account[], favourite: Category, favouriteAccount: string): Initial {
  const exists = (id?: string) => (id && accounts.some((a) => a.id === id) ? id : '')
  // A stale or no-longer-debt link starts empty, so the user must pick a real debt.
  const debt = (id?: string) => (id && accounts.some((a) => a.id === id && a.kind === 'debt') ? id : '')
  if (tx && isDebtPayment(tx)) {
    // Debt payments re-open in the expense form they were created from.
    return { kind: 'expense', category: 'debtPayment', accountID: exists(tx.fromAccountID), debtAccountID: debt(tx.toAccountID), fromAccountID: '', toAccountID: '' }
  }
  if (tx && isLoanReceived(tx)) {
    // Borrowings re-open in the income form they were created from.
    return { kind: 'income', category: 'loanReceived', accountID: exists(tx.toAccountID), debtAccountID: debt(tx.fromAccountID), fromAccountID: '', toAccountID: '' }
  }
  // New entries default to the regular account used most, so money comes from somewhere unless the user says otherwise.
  return {
    kind: tx?.kind ?? 'expense',
    category: tx?.category ?? favourite,
    accountID: tx ? exists(tx.accountID) : favouriteAccount,
    fromAccountID: exists(tx?.fromAccountID),
    toAccountID: exists(tx?.toAccountID),
    debtAccountID: '',
  }
}

export function TransactionEditorSheet({ open, editing, onClose, onDelete }: { open: boolean; editing: Transaction | null; onClose: () => void; onDelete?: () => void }) {
  const { data, now, addTransaction, updateTransaction, createAccount } = useStore()
  const accounts = data.accounts
  const [init] = useState(() => initialState(
    editing, accounts,
    frequentCategories(data.transactions, 'expense', expenseCategories, 1)[0] ?? 'groceries',
    frequentAccounts(data.transactions, accounts.filter(isEveryday).map((a) => a.id))[0] ?? '',
  ))
  // Opening an existing entry on a phone shouldn't raise the keyboard; a new one starts in the amount.
  const [touch] = useState(() => typeof matchMedia === 'function' && matchMedia('(pointer: coarse)').matches)
  const form = useRef<HTMLDivElement>(null)
  /** Adding several in a row: the sheet stays open after each one and keeps the category, account and date. */
  const [keepAdding, setKeepAdding] = useState(false)
  const [added, setAdded] = useState<{ count: number; last: string } | null>(null)
  /** The day is picked; the time of day comes from the original entry, or from the moment the sheet opened. */
  const [timeSource] = useState(() => (editing ? parseISO(editing.date) : new Date()))

  // The note doubles as the title. Untitled entries are stored under their category's name, so that reads as "no note".
  const [title, setTitle] = useState(() => (editing && editing.title !== categoryMeta[editing.category].title ? editing.title : ''))
  const [amount, setAmount] = useState<number | null>(editing?.amount ?? null)
  const [amountText, setAmountText] = useState(editing ? String(editing.amount) : '')
  const [currency, setCurrency] = useState<CurrencyCode>(
    editing?.currency ?? accounts.find((a) => a.id === init.accountID)?.currency ?? data.displayCurrency,
  )
  /** Cross-currency transfer: what lands on the destination, in its currency. */
  const [received, setReceived] = useState<number | null>(editing?.toAmount ?? null)
  const [receivedEdited, setReceivedEdited] = useState(editing?.toAmount != null)
  // A new entry is usually typed in the chosen account's currency.
  const pickAccount = (id: string) => {
    setAccountID(id)
    if (!editing) { const a = accounts.find((x) => x.id === id); if (a) setCurrency(a.currency) }
  }
  const pickFrom = (id: string) => {
    setFromAccountID(id)
    // The destination list hides the source, so a destination equal to the new source is cleared.
    if (id && id !== NEW && id === toAccountID) setToAccountID('')
    if (!editing) { const a = accounts.find((x) => x.id === id); if (a) setCurrency(a.currency) }
  }
  // Where transfers usually start and where they usually land, ranked separately.
  // Only plain transfers count: loans and debt payments also have two ends, but they aren't moves between your own accounts.
  const transfers = useMemo(() => data.transactions.filter((x) => x.kind === 'transfer' && x.category === 'transfer'), [data.transactions])
  // Accounts never used as an end fill in regular-first, so a debt doesn't take a top spot just by sorting first.
  const endOrder = useMemo(() => [...accounts.filter(isEveryday), ...accounts.filter((a) => !isEveryday(a))].map((a) => a.id), [accounts])
  const rankedFrom = useMemo(() => frequentAccounts(transfers, endOrder, ['fromAccountID']), [transfers, endOrder])
  const rankedTo = useMemo(() => frequentAccounts(transfers, endOrder, ['toAccountID']), [transfers, endOrder])
  const swapEnds = () => {
    const [from, to, fromName, toName] = [fromAccountID, toAccountID, newFromName, newToName]
    setFromAccountID(to); setToAccountID(from); setNewFromName(toName); setNewToName(fromName)
    if (!editing) { const a = accounts.find((x) => x.id === to); if (a) setCurrency(a.currency) }
  }
  const [kind, setKind] = useState<TransactionKind>(init.kind)
  const [category, setCategory] = useState<Category>(init.category)
  const [day, setDay] = useState(() => startOfDay(timeSource))
  const [note, setNote] = useState(editing?.note ?? '')
  const [accountID, setAccountID] = useState(init.accountID)
  const [fromAccountID, setFromAccountID] = useState(init.fromAccountID)
  const [toAccountID, setToAccountID] = useState(init.toAccountID)
  // With a single debt there is nothing to choose: a new payment goes toward it.
  const onlyDebtID = () => { const debts = accounts.filter((a) => a.kind === 'debt' && !a.closed); return debts.length === 1 ? debts[0].id : '' }
  const [debtAccountID, setDebtAccountID] = useState(() => (
    !editing && init.kind === 'expense' && init.category === 'debtPayment' ? onlyDebtID() : init.debtAccountID
  ))
  const [newFromName, setNewFromName] = useState('')
  const [newToName, setNewToName] = useState('')
  const [newDebtName, setNewDebtName] = useState('')
  // Editing a debt payment / loan whose debt was deleted: say so until the user picks something else.
  const [staleDebt, setStaleDebt] = useState(() => editing !== null && (isDebtPayment(editing) || isLoanReceived(editing)) && init.debtAccountID === '')

  const find = (id: string) => (id && id !== NEW ? accounts.find((a) => a.id === id) : undefined)
  // Closed accounts stay out of the lists unless this entry already uses one.
  const debtAccounts = accounts.filter((a) => a.kind === 'debt' && (!a.closed || a.id === debtAccountID))
  // Spending and income happen in your own accounts, not in money other people are holding.
  const regularAccounts = accounts.filter(isEveryday)
  const transferAccounts = accounts.filter((a) => !a.closed || a.id === fromAccountID || a.id === toAccountID)

  const isDebtPaymentEntry = kind === 'expense' && category === 'debtPayment'
  const isLoanEntry = kind === 'income' && category === 'loanReceived'
  const needsRealAccount = isDebtPaymentEntry || isLoanEntry
  const accountRowLabel = isDebtPaymentEntry ? t('From account') : isLoanEntry ? t('Deposit to') : t('Account')

  const availableCategories = useMemo(() => {
    let list = kind === 'income' ? incomeCategories : expenseCategories
    // "Debt payment" only makes sense once a debt account exists — unless this entry already is one.
    if (debtAccounts.length === 0 && category !== 'debtPayment') list = list.filter((c) => c !== 'debtPayment')
    return list
  }, [kind, category, debtAccounts.length])
  // The five the user picks most often come first; the rest sit behind "More".
  const topCategories = useMemo(
    () => (kind === 'transfer' ? [] : frequentCategories(data.transactions, kind, availableCategories, 5)),
    [data.transactions, kind, availableCategories],
  )

  const changeKind = (next: TransactionKind) => {
    setKind(next)
    if (next === 'transfer') {
      setCategory('transfer')
      // A new transfer starts from the account money usually leaves.
      if (!editing && !fromAccountID && rankedFrom[0]) pickFrom(rankedFrom[0])
    }
    else if (next !== kind) {
      const list = next === 'income' ? incomeCategories : expenseCategories
      if (!list.includes(category)) setCategory(frequentCategories(data.transactions, next, list, 1)[0] ?? list[0])
    }
    setDebtAccountID('')
    setNewDebtName('')
    setStaleDebt(false)
  }
  const changeCategory = (next: Category) => {
    setCategory(next)
    setDebtAccountID(kind === 'expense' && next === 'debtPayment' ? onlyDebtID() : '')
    setNewDebtName('')
    setStaleDebt(false)
  }

  // Transfer endpoints
  const endpointName = (sel: string, typed: string) => (sel === NEW ? typed.trim() : find(sel)?.name ?? '')
  const resolvedFrom = endpointName(fromAccountID, newFromName)
  const resolvedTo = endpointName(toAccountID, newToName)
  const sameEndpoints = resolvedFrom !== '' && resolvedFrom.localeCompare(resolvedTo, undefined, { sensitivity: 'accent' }) === 0

  // Validation
  const trimmedTitle = title.trim()
  const amountErr = amountError(amount, amountText)
  const date = new Date(day.getFullYear(), day.getMonth(), day.getDate(), timeSource.getHours(), timeSource.getMinutes(), timeSource.getSeconds())
  const chosenDebt = debtAccounts.find((a) => a.id === debtAccountID)
  const chosenAccount = find(accountID)
  const newDebtTrimmed = newDebtName.trim()
  const newDebtClash = debtAccountID === NEW && newDebtTrimmed !== ''
    ? accounts.find((a) => a.name.localeCompare(newDebtTrimmed, undefined, { sensitivity: 'accent' }) === 0)
    : undefined

  let debtError: string | undefined
  if (isDebtPaymentEntry && debtAccounts.length === 0) debtError = t('No debt accounts left. Choose another category.')
  else if (staleDebt && needsRealAccount && debtAccountID === '') debtError = t('The debt this was linked to no longer exists. Choose another, or change the category.')
  if (newDebtClash) debtError = t('You already have an account named “{name}”.', { name: newDebtClash.name })

  let accountError: string | undefined
  if (needsRealAccount && regularAccounts.length === 0) accountError = t('Add a regular account in Accounts first.')

  // The destination account when it holds a different currency than the amount typed.
  const destination = kind === 'transfer' ? find(toAccountID) : undefined
  const crossCurrency = destination && destination.currency !== currency ? destination : undefined
  const suggestedReceived = crossCurrency ? convert(data.rates, amount ?? 0, currency, crossCurrency.currency) : 0
  const receivedErr = crossCurrency && receivedEdited && !isValidAmount(received) ? t('Enter the amount that arrived, above 0.') : undefined

  const canSave = (() => {
    if (!isValidAmount(amount)) return false
    if (kind === 'transfer') return resolvedFrom !== '' && resolvedTo !== '' && !sameEndpoints && !receivedErr
    if (needsRealAccount && (!chosenAccount || chosenAccount.kind !== 'regular')) return false
    if (isDebtPaymentEntry) return chosenDebt !== undefined
    if (isLoanEntry) return debtAccountID === NEW ? newDebtTrimmed !== '' && !newDebtClash : chosenDebt !== undefined
    return true
  })()

  // Why Add can't go through yet, said when it is pressed early: a greyed-out button explains nothing.
  const whyNot = (() => {
    if (!isValidAmount(amount)) return amountErr ?? t('Enter an amount.')
    if (kind === 'transfer') {
      if (resolvedFrom === '' || resolvedTo === '') return t('Choose where the money goes from and to.')
      if (sameEndpoints) return t('Choose two different accounts.')
      return receivedErr
    }
    if (needsRealAccount && (!chosenAccount || chosenAccount.kind !== 'regular')) return accountError ?? t('Choose an account.')
    if (isDebtPaymentEntry && !chosenDebt) return debtError ?? t('Choose the debt this pays to continue.')
    if (isLoanEntry && !canSave) return debtError ?? (debtAccountID === NEW ? t('Name the new debt.') : t('Choose where this money was borrowed from to continue.'))
    return undefined
  })()

  // The entries made over and over, ready to fill the form in one tap.
  const repeats = useMemo(() => (editing ? [] : frequentEntries(data, 3, now)), [editing, data, now])
  const applyRepeat = (e: EntryTemplate) => {
    setKind(e.kind)
    setCategory(e.category)
    setAmount(e.amount)
    setAmountText(String(e.amount))
    setCurrency(e.currency)
    setAccountID(e.accountID ?? '')
    setTitle(e.title === categoryMeta[e.category].title ? '' : e.title)
    setDebtAccountID('')
    setNewDebtName('')
    setStaleDebt(false)
  }
  /** The same entry again, dated now. */
  const repeatToday = () => {
    if (!editing) return
    const { id: _id, importID: _importID, ...copy } = editing
    addTransaction({ ...copy, date: toISO(new Date()) })
    onClose()
  }

  const save = (): void | false => {
    if (!isValidAmount(amount)) return
    let storedKind: TransactionKind = kind
    let storedCategory: Category = kind === 'transfer' ? 'transfer' : category
    let from: Account | undefined
    let to: Account | undefined

    if (kind === 'transfer') {
      from = fromAccountID === NEW ? createAccount(newFromName, currency) : find(fromAccountID)
      to = toAccountID === NEW ? createAccount(newToName, currency) : find(toAccountID)
    } else if (isDebtPaymentEntry) {
      // A debt payment is a transfer under the hood: source account → debt account. Stats still count it as spending.
      storedKind = 'transfer'
      storedCategory = 'debtPayment'
      from = chosenAccount
      to = chosenDebt
    } else if (isLoanEntry) {
      // Borrowing: debt account → deposit account. Income stats untouched.
      storedKind = 'transfer'
      storedCategory = 'loanReceived'
      from = debtAccountID === NEW ? createAccount(newDebtName, currency, 'debt') : chosenDebt
      to = chosenAccount
    }

    const isTransferForm = storedKind === 'transfer'
    const transaction: Transaction = {
      id: editing?.id ?? newID(),
      title: trimmedTitle || categoryMeta[storedCategory].title,
      amount,
      currency,
      category: storedCategory,
      kind: storedKind,
      // Keep the original timestamp (with its seconds) when the date wasn't touched.
      date: editing && isSameDay(day, timeSource) ? editing.date : toISO(date),
      note: note.trim(),
      // An edited bank row must stay recognised, or the next import would add it again.
      ...(editing?.importID ? { importID: editing.importID } : {}),
      ...(isTransferForm
        // Names duplicated for JSON readability + pre-account file compat.
        ? { fromAccountID: from?.id, toAccountID: to?.id, fromAccount: from?.name, toAccount: to?.name }
        : { accountID: accountID || undefined }),
      // Fix what arrived on a cross-currency transfer so a later rate edit never re-prices it.
      ...(crossCurrency && to && to.currency !== currency
        ? { toAmount: receivedEdited && received != null ? received : suggestedReceived, toCurrency: to.currency }
        : {}),
    }
    if (editing) { updateTransaction(transaction); return }
    addTransaction(transaction)
    if (!keepAdding) return
    // Ready for the next one: the amount and note clear, everything else stays as it was.
    setAdded((p) => ({ count: (p?.count ?? 0) + 1, last: `${transactionTitle(transaction)}, ${money(amount, currency)}` }))
    setAmount(null)
    setAmountText('')
    setTitle('')
    setReceived(null)
    setReceivedEdited(false)
    const amountField = form.current?.querySelector<HTMLInputElement>('input[inputmode="decimal"]')
    amountField?.focus()
    amountField?.scrollIntoView({ block: 'center' })
    return false
  }

  const accountOptions = (() => {
    const list = [...regularAccounts]
    // Keep an existing link to another kind of account visible rather than silently dropping it.
    const current = find(accountID)
    if (current && !list.includes(current) && !needsRealAccount) list.push(current)
    return list
  })()

  // The account buttons: most-used first, each with its balance; "No account" last where it's allowed.
  const accountChoices: AccountChoice[] = [
    ...accountOptions.map((a) => ({ key: a.id, title: a.name, detail: compactMoney(balanceOf(data, a), a.currency), icon: iconName(a.icon), tint: accountTint(a) })),
    ...(needsRealAccount ? [] : [{ key: '', title: t('No account'), icon: 'x', tint: 'var(--tint-gray)' }]),
  ]
  const rankedAccounts = frequentAccounts(data.transactions, accountOptions.map((a) => a.id))

  const remaining = chosenDebt ? Math.abs(Math.min(0, balanceOf(data, chosenDebt))) : 0

  return (
    <Sheet open={open} title={editing ? t('Edit transaction') : t('New transaction')} saveTitle={editing ? t('Save') : t('Add')} canSave={canSave} whyNot={whyNot}
      onSave={save} onClose={onClose} autoFocus={!editing || !touch} cancelTitle={added ? t('Done') : undefined}
      status={added ? t('Added {entry}. Enter the next one.', { entry: added.last }) : undefined}>
      {repeats.length > 0 && (
        <div className="field">
          <span className="field-label" id="repeat-label">{t('Repeat')}</span>
          <div className="quick-row" role="group" aria-labelledby="repeat-label">
            {repeats.map((e) => (
              <button key={[e.kind, e.category, e.amount, e.currency, e.accountID, e.title].join('|')} type="button" className="quick-chip" onClick={() => applyRepeat(e)}>
                <CategoryBadge category={e.category} size={32} />
                <span className="quick-chip-text">
                  <span className="truncate">{transactionTitle(e)}</span>
                  <span className="num">{money(e.amount, e.currency)}</span>
                </span>
              </button>
            ))}
          </div>
        </div>
      )}
      <Field label={t('Amount')} error={amountErr}>
        {(id, describedBy) => (
          <div className="input-row" ref={form}>
            <AmountInput id={id} value={amount} onChange={setAmount} onInput={(e) => setAmountText(e.currentTarget.value)}
              aria-describedby={describedBy} aria-invalid={amountErr ? true : undefined} data-required-empty={amount === null ? '' : undefined} />
            <CurrencySelect value={currency} onChange={setCurrency} ariaLabel={t('Currency')} />
          </div>
        )}
      </Field>

      <div className="field">
        <span className="field-label" aria-hidden="true">{t('Kind')}</span>
        <Segmented label={t('Kind')} block options={kindOptions.map((o) => ({ ...o, label: t(o.label) }))} value={kind} onChange={changeKind} />
      </div>

      {kind === 'transfer' ? (
        <>
          <EndpointPicker label={t('From account')} nameLabel={t('From account name')} value={fromAccountID} onChange={pickFrom}
            newName={newFromName} onNewName={setNewFromName} accounts={transferAccounts} ranked={rankedFrom} />
          <div className="swap-row">
            <Button variant="ghost" icon="arrow-up-down" onClick={swapEnds} disabled={!fromAccountID && !toAccountID}>{t('Swap')}</Button>
          </div>
          <EndpointPicker label={t('To account')} nameLabel={t('To account name')} value={toAccountID} onChange={setToAccountID}
            newName={newToName} onNewName={setNewToName} accounts={transferAccounts} ranked={rankedTo}
            exclude={fromAccountID && fromAccountID !== NEW ? fromAccountID : undefined}
            error={sameEndpoints ? t('Choose two different accounts.') : undefined} />
          {crossCurrency && (
            <Field label={t('Amount received')} error={receivedErr}
              hint={t('{account} is in {currency}. At your current rate that’s {amount}; edit it to what the bank actually credited.', { account: crossCurrency.name, currency: crossCurrency.currency, amount: money(suggestedReceived, crossCurrency.currency) })}>
              {(id, describedBy) => (
                <div className="input-row" style={{ alignItems: 'center' }}>
                  <AmountInput id={id} value={receivedEdited ? received : suggestedReceived}
                    onChange={(v) => { setReceived(v); setReceivedEdited(true) }} aria-describedby={describedBy} aria-invalid={receivedErr ? true : undefined} />
                  <span className="muted" style={{ flex: 'none' }}>{crossCurrency.currency}</span>
                </div>
              )}
            </Field>
          )}
        </>
      ) : (
        <>
          <div className="field">
            <span className="field-label" aria-hidden="true">{t('Category')}</span>
            <CategoryChips label={t('Category')} top={topCategories} all={availableCategories} value={category} onChange={changeCategory}
              tone={kind === 'income' ? 'income' : 'expense'} />
          </div>

          {isDebtPaymentEntry && (
            <Field label={t('Pay toward')} error={debtError} hint={!chosenDebt && !debtError ? t('Choose the debt this pays to continue.') : undefined}>
              {(id, describedBy) => (
                <div className="stack-tight">
                  <Select id={id} value={debtAccountID} onChange={(e) => setDebtAccountID(e.target.value)} aria-describedby={describedBy}>
                    <option value="">{t('Choose debt…')}</option>
                    {debtAccounts.map((d) => (
                      <option key={d.id} value={d.id}>{t('{name}, {amount} left', { name: d.name, amount: money(Math.abs(balanceOf(data, d)), d.currency) })}</option>
                    ))}
                  </Select>
                  {chosenDebt && remaining > 0 && (
                    <Button variant="link" className="num" style={{ minHeight: 36, alignSelf: 'flex-start' }}
                      onClick={() => { setAmount(remaining); setAmountText(String(remaining)); setCurrency(chosenDebt.currency) }}>
                      {t('Pay in full: {amount}', { amount: money(remaining, chosenDebt.currency) })}
                    </Button>
                  )}
                </div>
              )}
            </Field>
          )}

          {isLoanEntry && (
            <>
              <Field label={t('From debt')} error={debtAccountID === NEW ? undefined : debtError}
                hint={debtAccountID === '' && !debtError ? t('Choose where this money was borrowed from to continue.') : undefined}>
                {(id, describedBy) => (
                  <Select id={id} value={debtAccountID} onChange={(e) => setDebtAccountID(e.target.value)} aria-describedby={describedBy}>
                    <option value="">{t('Choose debt…')}</option>
                    {debtAccounts.map((d) => (
                      <option key={d.id} value={d.id}>{t('{name}, owes {amount}', { name: d.name, amount: money(Math.abs(Math.min(0, balanceOf(data, d))), d.currency) })}</option>
                    ))}
                    <option value={NEW}>{t('New debt…')}</option>
                  </Select>
                )}
              </Field>
              {debtAccountID === NEW && (
                <Field label={t('Debt name')} error={debtError}>
                  {(id, describedBy) => (
                    <TextInput id={id} value={newDebtName} placeholder={t('e.g. Bank loan')} autoComplete="off" onChange={(e) => setNewDebtName(e.target.value)}
                      aria-describedby={describedBy} aria-invalid={newDebtClash ? true : undefined} />
                  )}
                </Field>
              )}
            </>
          )}

          {(accounts.length > 0 || needsRealAccount) && (
            <div className="field">
              <span className="field-label" aria-hidden="true">{accountRowLabel}</span>
              {/* Debt payments and loans must move real money, so they offer no "No account". */}
              <AccountPicker label={accountRowLabel} choices={accountChoices} ranked={rankedAccounts} value={accountID} onChange={pickAccount}
                describedBy={accountError ? 'account-error' : undefined} invalid={!!accountError} />
              {accountError && <span id="account-error" className="field-error" role="alert"><Icon name="alert-circle" size={14} />{accountError}</span>}
            </div>
          )}
        </>
      )}

      <div className="field">
        <span className="field-label" aria-hidden="true">{t('Date')}</span>
        <DayPicker label={t('Date')} value={day} onChange={setDay} now={now} />
      </div>

      <Field label={t('Note')}>
        {(id) => <TextInput id={id} value={title} placeholder={t('Optional')} autoComplete="off" onChange={(e) => setTitle(e.target.value)} />}
      </Field>

      {!editing && (
        <Switch checked={keepAdding} onChange={setKeepAdding} label={t('Add another after this one')} />
      )}

      {editing && (
        <div className="sheet-actions">
          <Button icon="repeat" onClick={repeatToday}>{t('Repeat today')}</Button>
          {onDelete && <Button variant="danger" icon="trash" onClick={onDelete}>{t('Delete transaction')}</Button>}
        </div>
      )}

      {/* Older and imported entries can carry extra details; keep them editable rather than hidden. */}
      {editing?.note && (
        <Field label={t('Details')}>
          {(id) => <TextInput id={id} value={note} placeholder={t('Optional')} autoComplete="off" onChange={(e) => setNote(e.target.value)} />}
        </Field>
      )}
    </Sheet>
  )
}

/**
 * Transfer endpoint: the account buttons (most used first, More for the rest), plus "New account…",
 * which reveals a name field. `exclude` hides the other end's account so both can't be the same.
 */
function EndpointPicker({ label, nameLabel, value, onChange, newName, onNewName, accounts, ranked, exclude, error }: {
  label: string; nameLabel: string; value: string; onChange: (v: string) => void; newName: string; onNewName: (v: string) => void
  accounts: Account[]; ranked: string[]; exclude?: string; error?: string
}) {
  const { data } = useStore()
  const isNew = value === NEW
  const choices: AccountChoice[] = [
    ...accounts.filter((a) => a.id !== exclude).map((a) => ({
      key: a.id, title: a.name, detail: compactMoney(balanceOf(data, a), a.currency), icon: iconName(a.icon), tint: accountTint(a),
    })),
    { key: NEW, title: t('New account…'), icon: 'plus', tint: 'var(--tint-gray)' },
  ]
  const errId = useId()
  return (
    <>
      <div className="field">
        <span className="field-label" aria-hidden="true">{label}</span>
        <AccountPicker label={label} choices={choices} ranked={ranked} value={value} onChange={onChange}
          describedBy={!isNew && error ? errId : undefined} invalid={!isNew && !!error} />
        {!isNew && error && <span id={errId} className="field-error" role="alert"><Icon name="alert-circle" size={14} />{error}</span>}
      </div>
      {isNew && (
        <Field label={nameLabel} error={error}>
          {(id, describedBy) => (
            <TextInput id={id} value={newName} placeholder={t('e.g. Kapital Visa')} autoComplete="off" onChange={(e) => onNewName(e.target.value)}
              aria-describedby={describedBy} aria-invalid={error ? true : undefined} />
          )}
        </Field>
      )}
    </>
  )
}
