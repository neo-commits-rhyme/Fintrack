import { useCallback, useState } from 'react'
import { useStore } from '../state/store'
import {
  accountColors, accountIcons, accountsOverview, balanceOf, balancesByCurrency, categoryMeta, convert, currencyMeta, dayLabel, debtProgress, fromDateInputValue, inDisplay,
  isEveryday, isLent, money, nextDebtPayment, openingBalanceFor, plainNumber, toDateInputValue, toISO, totalAccountsBalance,
  type Account, type AccountKind, type CurrencyCode, type Tint,
} from '../core'
import {
  accountTint, BalanceSplit, AmountInput, Button, Card, ColorPicker, ConfirmDialog, CurrencySelect, EmptyState, Field, Icon, IconPicker, iconName, Menu, Page,
  ProgressBar, Segmented, Select, Sheet, Switch, TextInput,
} from '../ui'
import { amountError } from './Transactions'
import { t } from '../i18n'

/** Each opening bumps `key`, so the sheet remounts with fresh state; closing keeps it mounted so focus returns. */
function useSheetSession<T>() {
  const [s, setS] = useState<{ open: boolean; item: T | null; key: number }>({ open: false, item: null, key: 0 })
  const show = useCallback((item: T | null) => setS((p) => ({ open: true, item, key: p.key + 1 })), [])
  const hide = useCallback(() => setS((p) => ({ ...p, open: false })), [])
  return { ...s, show, hide }
}

const sameName = (a: string, b: string) => a.localeCompare(b, undefined, { sensitivity: 'accent' }) === 0

/** Remaining debt as a positive number (0 when the debt is paid off or in credit). */
function owed(balance: number): number {
  return Math.abs(Math.min(0, balance))
}

/** Half of the currency's smallest displayed unit, so a typed "$100" can settle a $99.996 debt. */
function tolerance(currency: CurrencyCode): number {
  return 0.5 * 10 ** -currencyMeta[currency].fractionDigits
}

/** A picked calendar day at the current time of day, like a date-only DatePicker seeded with Date(). */
function dayAtNow(value: string): Date | null {
  const day = fromDateInputValue(value)
  if (!day) return null
  const now = new Date()
  day.setHours(now.getHours(), now.getMinutes(), now.getSeconds())
  return day
}

// ---------- Screen ----------

const transactionsOf = (a: Account) => `#/transactions?account=${encodeURIComponent(a.id)}`

export function AccountsScreen() {
  const { data, deleteAccount } = useStore()
  const editor = useSheetSession<Account>()
  const pay = useSheetSession<Account>()
  const borrow = useSheetSession<Account>()
  const lend = useSheetSession<{ account: Account; mode: 'lend' | 'return' }>()
  const [pendingDeletion, setPendingDeletion] = useState<Account | null>(null)

  const accounts = data.accounts.filter((a) => !a.closed)
  const closed = data.accounts.filter((a) => a.closed)
  const overview = accountsOverview(data)
  const dc = data.displayCurrency
  const caption = [
    // The converted total only adds information when more than one currency is counted.
    ...(balancesByCurrency(data).length > 1 ? [t('≈ {amount} at your rates', { amount: money(totalAccountsBalance(data), dc) })] : []),
    ...(overview.counted < overview.total ? [t('{n} of {total} accounts counted', { n: overview.counted, total: overview.total })] : []),
  ].join(' · ')
  // The headline only covers counted accounts, so say what everything adds up to when it leaves something out.
  const hasDebt = overview.debts > 0
  const hasLent = Math.abs(overview.lent) >= 0.005
  const breakdown = overview.counted < overview.total || hasDebt || hasLent
    ? [
      { label: t('In all accounts'), value: money(overview.assets, dc), tone: '' },
      ...(hasLent ? [{ label: t('Owed to you'), value: money(overview.lent, dc), tone: '' }] : []),
      ...(hasDebt ? [{ label: t('Debts'), value: `−${money(overview.debts, dc)}`, tone: 'expense' }] : []),
      ...(hasDebt || hasLent ? [{ label: hasDebt ? t('Left after debts') : t('Altogether'), value: money(overview.net, dc), tone: overview.net < 0 ? 'expense' : '' }] : []),
    ]
    : []

  return (
    <Page
      title={t('Accounts')}
      actions={<Button icon="plus" onClick={() => editor.show(null)}>{t('New account')}</Button>}
    >
      {data.accounts.length === 0 ? (
        <Card>
          <EmptyState icon="credit-card" title={t('No accounts yet')}
            message={t('Add your cash, cards and bank accounts to see where your money lives. Transfers move balances between them.')}>
            <Button variant="primary" icon="plus" onClick={() => editor.show(null)} style={{ marginBlockStart: 6 }}>{t('New account')}</Button>
          </EmptyState>
        </Card>
      ) : (
        <>
          <Card>
            <div className="stack-tight" style={{ gap: 6 }}>
              <span className="caption">{t('Total balance')}</span>
              <BalanceSplit items={balancesByCurrency(data)} display={data.displayCurrency} size="stat"
                convertTo={(amount, from) => inDisplay(data, amount, from)} />
              {caption && <span className="micro faint num">{caption}</span>}
            </div>
            {breakdown.length > 0 && (
              <dl className="totals-list">
                {breakdown.map((row) => (
                  <div key={row.label}>
                    <dt className="caption">{row.label}</dt>
                    <dd className={`num ${row.tone}`}>{row.value}</dd>
                  </div>
                ))}
              </dl>
            )}
          </Card>

          <div className="grid grid-auto-280">
            {accounts.map((a, i) => (
              <AccountCard key={a.id} account={a} isFirst={i === 0} isLast={i === accounts.length - 1}
                onEdit={() => editor.show(a)}
                onDelete={() => setPendingDeletion(a)}
                onPay={() => pay.show(a)}
                onBorrow={() => borrow.show(a)}
                onLend={(mode) => lend.show({ account: a, mode })} />
            ))}
          </div>

          {closed.length > 0 && (
            <Card>
              <details className="closed-accounts">
                <summary>
                  <span className="grow">{t('Closed accounts')} · {closed.length}</span>
                  <Icon name="chevron-right" size={18} strokeWidth={2} />
                </summary>
                <div className="list">
                  {closed.map((a) => <ClosedRow key={a.id} account={a} onDelete={() => setPendingDeletion(a)} />)}
                </div>
              </details>
            </Card>
          )}
        </>
      )}

      {editor.key > 0 && <AccountEditorSheet key={`editor-${editor.key}`} open={editor.open} editing={editor.item} onClose={editor.hide} />}
      {pay.key > 0 && pay.item && <PayDebtSheet key={`pay-${pay.key}`} open={pay.open} debtID={pay.item.id} fallback={pay.item} onClose={pay.hide} />}
      {borrow.key > 0 && borrow.item && <BorrowSheet key={`borrow-${borrow.key}`} open={borrow.open} debtID={borrow.item.id} fallback={borrow.item} onClose={borrow.hide} />}
      {lend.key > 0 && lend.item && <LentSheet key={`lend-${lend.key}`} open={lend.open} mode={lend.item.mode} accountID={lend.item.account.id} fallback={lend.item.account} onClose={lend.hide} />}

      <ConfirmDialog
        open={pendingDeletion !== null}
        title={t('Delete account?')}
        message={pendingDeletion
          ? t('Transactions and transfers that used “{name}” are kept, but lose their link to it. This cannot be undone.', { name: pendingDeletion.name })
          : ''}
        confirmTitle={pendingDeletion ? t('Delete “{name}”', { name: pendingDeletion.name }) : t('Delete')}
        onConfirm={() => { if (pendingDeletion) deleteAccount(pendingDeletion.id) }}
        onClose={() => setPendingDeletion(null)}
      />
    </Page>
  )
}

// ---------- Account card ----------

function AccountCard({ account, isFirst, isLast, onEdit, onDelete, onPay, onBorrow, onLend }: {
  account: Account; isFirst: boolean; isLast: boolean; onEdit: () => void; onDelete: () => void; onPay: () => void; onBorrow: () => void
  onLend: (mode: 'lend' | 'return') => void
}) {
  const { data, now, updateAccount, moveAccount } = useStore()
  const balance = balanceOf(data, account)
  const isDebt = account.kind === 'debt'
  const lent = isLent(account)
  const tint = accountTint(account)
  // Nothing left in it or on it: a paid-off debt, a loan that came back, an emptied account.
  const settled = Math.abs(balance) < tolerance(account.currency)
  const progress = isDebt && balance < 0 ? debtProgress(data, account) : null
  const next = isDebt ? nextDebtPayment(data, account, now) : null
  const nextLine = next
    ? next.amount !== null && next.date ? t('Next: {amount} by {date}', { amount: money(next.amount, account.currency), date: dayLabel(next.date, now) })
      : next.date ? t('Next payment by {date}', { date: dayLabel(next.date, now) })
      : next.amount !== null ? t('{amount} a month', { amount: money(next.amount, account.currency) }) : null
    : null

  return (
    <div className={account.color ? 'account-card' : undefined} style={{ minWidth: 0, ['--account-tint' as string]: tint }}
      onDoubleClick={(e) => { if (!(e.target as HTMLElement).closest('button, input, label, select')) onEdit() }}>
      <Card className="account-tile">
        <div className="account-tile-top">
          <span className="badge" style={{ width: 36, height: 36, borderRadius: 11, ['--tint' as string]: tint }} aria-hidden="true">
            <Icon name={iconName(account.icon)} size={17} strokeWidth={2} />
          </span>
          {/* The name and balance open this account's transactions; everything else is in the menu. */}
          <a href={transactionsOf(account)} className="account-tile-main account-tile-link" title={t('Show transactions')}>
            <span className="row" style={{ gap: 6, minWidth: 0 }}>
              <span className="row-title truncate">{account.name}</span>
              <span className="micro muted" style={{ flex: 'none' }}>{account.currency}</span>
              {isDebt && (settled ? <span className="tag tag-income">{t('Paid off')}</span> : <span className="tag tag-expense">{t('Debt')}</span>)}
              {lent && <span className="tag">{t('Lent')}</span>}
            </span>
            <span className="account-tile-balance">
              <span className={`num ${balance < 0 ? 'expense' : ''}`}>{money(balance, account.currency)}</span>
              {account.currency !== data.displayCurrency && (
                <span className="micro muted num">≈ {money(inDisplay(data, balance, account.currency), data.displayCurrency)}</span>
              )}
              {!account.includeInTotal && <span className="micro muted">{t('not in total')}</span>}
            </span>
          </a>
          <Menu
            size="sm"
            label={t('Options for {name}', { name: account.name })}
            items={[
              { label: t('Show transactions'), icon: 'list-checks', onSelect: () => { location.hash = transactionsOf(account) } },
              { label: t('Edit account'), icon: 'pencil', onSelect: onEdit },
              account.includeInTotal
                ? { label: t('Leave out of total'), icon: 'x', onSelect: () => updateAccount({ ...account, includeInTotal: false }) }
                : { label: t('Count in total'), icon: 'check', onSelect: () => updateAccount({ ...account, includeInTotal: true }) },
              ...(isFirst ? [] : [{ label: t('Move up'), icon: 'arrow-up', onSelect: () => moveAccount(account.id, -1) }]),
              ...(isLast ? [] : [{ label: t('Move down'), icon: 'arrow-down', onSelect: () => moveAccount(account.id, 1) }]),
              ...(isDebt ? [{ label: t('Borrow more…'), icon: 'arrow-down-circle', onSelect: onBorrow }] : []),
              ...(lent ? [{ label: t('Lend more…'), icon: 'hand-coins', onSelect: () => onLend('lend') }] : []),
              ...(settled ? [{ label: t('Close account'), icon: 'archive', onSelect: () => updateAccount({ ...account, closed: true, includeInTotal: false }) }] : []),
              { label: t('Delete account…'), icon: 'trash', danger: true, onSelect: onDelete },
            ]}
          />
        </div>

        {isDebt && balance < 0 && (
          <div className="account-tile-foot">
            <div className="debt-plan">
              {/* An untouched bar says nothing; it appears with the first payment. */}
              {progress && progress.paid >= tolerance(account.currency) && (
                <>
                  <ProgressBar fraction={progress.fraction} tint={tint} label={t('{name}: paid off', { name: account.name })} />
                  <span className="micro muted num">{t('Paid {paid} of {total}', { paid: money(progress.paid, account.currency), total: money(progress.borrowed, account.currency) })}</span>
                </>
              )}
              {nextLine && <span className="micro num" style={{ fontWeight: 500 }}>{nextLine}</span>}
            </div>
            <Button size="sm" onClick={onPay}>{t('Pay…')}</Button>
          </div>
        )}
        {lent && balance > 0 && (
          <div className="account-tile-foot">
            <span className="micro muted">{t('Owed to you')}</span>
            <Button size="sm" onClick={() => onLend('return')}>{t('Got back…')}</Button>
          </div>
        )}
      </Card>
    </div>
  )
}

/** A closed account: out of the way, still linked to its transactions, one tap to bring back. */
function ClosedRow({ account, onDelete }: { account: Account; onDelete: () => void }) {
  const { data, updateAccount } = useStore()
  return (
    <div className="list-row">
      <span className="badge" style={{ width: 32, height: 32, ['--tint' as string]: 'var(--tint-gray)' }} aria-hidden="true">
        <Icon name={iconName(account.icon)} size={15} strokeWidth={2} />
      </span>
      <div className="row-main">
        <span className="row-title truncate">{account.name}</span>
        <span className="row-detail num">{money(balanceOf(data, account), account.currency)}</span>
      </div>
      <Menu
        size="sm"
        label={t('Options for {name}', { name: account.name })}
        items={[
          { label: t('Show transactions'), icon: 'list-checks', onSelect: () => { location.hash = transactionsOf(account) } },
          { label: t('Reopen account'), icon: 'archive-restore', onSelect: () => updateAccount({ ...account, closed: false }) },
          { label: t('Delete account…'), icon: 'trash', danger: true, onSelect: onDelete },
        ]}
      />
    </div>
  )
}

// ---------- Pay debt sheet ----------

/** Quick payment into a debt account — the same "debt payment" transfer as Expense → Debt payment. */
function PayDebtSheet({ open, debtID, fallback, onClose }: { open: boolean; debtID: string; fallback: Account; onClose: () => void }) {
  const { data, addTransaction } = useStore()
  const debt = data.accounts.find((a) => a.id === debtID) ?? fallback
  const regular = data.accounts.filter(isEveryday)
  const remaining = owed(balanceOf(data, debt))

  // A debt with a set instalment starts on it.
  const [amount, setAmount] = useState<number | null>(() => (debt.monthlyPayment ? Math.min(debt.monthlyPayment, remaining) || null : null))
  const [amountText, setAmountText] = useState(() => plainNumber(amount))
  const [sourceID, setSourceID] = useState('')
  const [dateValue, setDateValue] = useState(() => toDateInputValue(new Date()))

  const tooMuch = amount !== null && Number.isFinite(amount) && amount > remaining + tolerance(debt.currency)
  const amountErr = amountError(amount, amountText) ?? (tooMuch ? t('That is more than you owe.') : undefined)
  const source = regular.find((a) => a.id === sourceID)
  const date = dayAtNow(dateValue)
  const canSave = amount !== null && !amountErr && source !== undefined && date !== null

  const save = () => {
    if (amount === null || !source || !date) return
    addTransaction({
      title: `${debt.name} payment`,
      amount,
      currency: debt.currency,
      category: 'debtPayment',
      kind: 'transfer',
      date: toISO(date),
      note: '',
      fromAccountID: source.id,
      toAccountID: debt.id,
      fromAccount: source.name,
      toAccount: debt.name,
    })
  }

  return (
    <Sheet open={open} title={t('Pay {name}', { name: debt.name })} saveTitle={t('Pay')} canSave={canSave} onSave={save} onClose={onClose}
      footnote={t('Counts as spending in your monthly stats. {amount} left on this debt.', { amount: money(remaining, debt.currency) })}>
      <Field label={t('Amount')} error={amountErr}>
        {(id, describedBy) => (
          <div className="stack-tight">
            <div className="input-row" style={{ alignItems: 'center' }}>
              <AmountInput id={id} value={amount} onChange={setAmount} onInput={(e) => setAmountText(e.currentTarget.value)}
                aria-describedby={describedBy} aria-invalid={amountErr ? true : undefined} />
              <span className="muted" style={{ flex: 'none' }}>{debt.currency}</span>
            </div>
            {remaining > 0 && (
              <Button variant="link" className="num" style={{ minHeight: 36, alignSelf: 'flex-start' }}
                onClick={() => { setAmount(remaining); setAmountText(plainNumber(remaining)) }}>
                {t('Pay in full: {amount}', { amount: money(remaining, debt.currency) })}
              </Button>
            )}
          </div>
        )}
      </Field>
      <SourceAccountField label={t('From account')} value={sourceID} onChange={setSourceID} accounts={regular}
        emptyHint={t('Add a regular account first, so the payment has somewhere to come from.')} />
      <DateField value={dateValue} onChange={setDateValue} valid={date !== null} />
    </Sheet>
  )
}

// ---------- Borrow sheet ----------

/** Take more money out of a debt: debt account → regular account. Neutral for income stats. */
function BorrowSheet({ open, debtID, fallback, onClose }: { open: boolean; debtID: string; fallback: Account; onClose: () => void }) {
  const { data, addTransaction } = useStore()
  const debt = data.accounts.find((a) => a.id === debtID) ?? fallback
  const regular = data.accounts.filter(isEveryday)

  const [amount, setAmount] = useState<number | null>(null)
  const [amountText, setAmountText] = useState('')
  const [depositID, setDepositID] = useState('')
  const [dateValue, setDateValue] = useState(() => toDateInputValue(new Date()))

  const amountErr = amountError(amount, amountText)
  const deposit = regular.find((a) => a.id === depositID)
  const date = dayAtNow(dateValue)
  const canSave = amount !== null && !amountErr && deposit !== undefined && date !== null

  const save = () => {
    if (amount === null || !deposit || !date) return
    addTransaction({
      title: `Borrowed from ${debt.name}`,
      amount,
      currency: debt.currency,
      category: 'loanReceived',
      kind: 'transfer',
      date: toISO(date),
      note: '',
      fromAccountID: debt.id,
      toAccountID: deposit.id,
      fromAccount: debt.name,
      toAccount: deposit.name,
    })
  }

  return (
    <Sheet open={open} title={t('Borrow from {name}', { name: debt.name })} saveTitle={t('Borrow')} canSave={canSave} onSave={save} onClose={onClose}
      footnote={t("The debt grows by this amount and the money goes to the chosen account. It doesn't count as income.")}>
      <Field label={t('Amount')} error={amountErr}>
        {(id, describedBy) => (
          <div className="input-row" style={{ alignItems: 'center' }}>
            <AmountInput id={id} value={amount} onChange={setAmount} onInput={(e) => setAmountText(e.currentTarget.value)}
              aria-describedby={describedBy} aria-invalid={amountErr ? true : undefined} />
            <span className="muted" style={{ flex: 'none' }}>{debt.currency}</span>
          </div>
        )}
      </Field>
      <SourceAccountField label={t('Deposit to')} value={depositID} onChange={setDepositID} accounts={regular}
        emptyHint={t('Add a regular account first, so the borrowed money has somewhere to land.')} />
      <DateField value={dateValue} onChange={setDateValue} valid={date !== null} />
    </Sheet>
  )
}

// ---------- Lend / got back sheet ----------

/** Money to or from someone who owes you: a plain transfer between one of your accounts and their lent account. */
function LentSheet({ open, mode, accountID, fallback, onClose }: { open: boolean; mode: 'lend' | 'return'; accountID: string; fallback: Account; onClose: () => void }) {
  const { data, addTransaction } = useStore()
  const account = data.accounts.find((a) => a.id === accountID) ?? fallback
  const own = data.accounts.filter(isEveryday)
  const owedToYou = Math.max(0, balanceOf(data, account))

  const [amount, setAmount] = useState<number | null>(null)
  const [amountText, setAmountText] = useState('')
  const [otherID, setOtherID] = useState('')
  const [dateValue, setDateValue] = useState(() => toDateInputValue(new Date()))

  const tooMuch = mode === 'return' && amount !== null && Number.isFinite(amount) && amount > owedToYou + tolerance(account.currency)
  const amountErr = amountError(amount, amountText) ?? (tooMuch ? t('That is more than you are owed.') : undefined)
  const other = own.find((a) => a.id === otherID)
  const date = dayAtNow(dateValue)
  const canSave = amount !== null && !amountErr && other !== undefined && date !== null

  const save = () => {
    if (amount === null || !other || !date) return
    const [from, to] = mode === 'lend' ? [other, account] : [account, other]
    addTransaction({
      title: categoryMeta.transfer.title,
      amount,
      currency: account.currency,
      category: 'transfer',
      kind: 'transfer',
      date: toISO(date),
      note: '',
      fromAccountID: from.id,
      toAccountID: to.id,
      fromAccount: from.name,
      toAccount: to.name,
    })
  }

  return (
    <Sheet open={open} title={mode === 'lend' ? t('Lend to {name}', { name: account.name }) : t('Got back from {name}', { name: account.name })}
      saveTitle={t('Save')} canSave={canSave} onSave={save} onClose={onClose}
      footnote={mode === 'lend'
        ? t('Saved as a transfer, so it doesn’t count as spending.')
        : t('Saved as a transfer, so it doesn’t count as income. {amount} is still owed to you.', { amount: money(owedToYou, account.currency) })}>
      <Field label={t('Amount')} error={amountErr}>
        {(id, describedBy) => (
          <div className="stack-tight">
            <div className="input-row" style={{ alignItems: 'center' }}>
              <AmountInput id={id} value={amount} onChange={setAmount} onInput={(e) => setAmountText(e.currentTarget.value)}
                aria-describedby={describedBy} aria-invalid={amountErr ? true : undefined} />
              <span className="muted" style={{ flex: 'none' }}>{account.currency}</span>
            </div>
            {mode === 'return' && owedToYou > 0 && (
              <Button variant="link" className="num" style={{ minHeight: 36, alignSelf: 'flex-start' }}
                onClick={() => { setAmount(owedToYou); setAmountText(plainNumber(owedToYou)) }}>
                {t('All of it: {amount}', { amount: money(owedToYou, account.currency) })}
              </Button>
            )}
          </div>
        )}
      </Field>
      <SourceAccountField label={mode === 'lend' ? t('From account') : t('Deposit to')} value={otherID} onChange={setOtherID} accounts={own}
        emptyHint={t('Add a regular account first.')} />
      <DateField value={dateValue} onChange={setDateValue} valid={date !== null} />
    </Sheet>
  )
}

/** Required regular-account picker: no "None", or money would vanish or appear from nowhere. */
function SourceAccountField({ label, value, onChange, accounts, emptyHint }: {
  label: string; value: string; onChange: (v: string) => void; accounts: Account[]; emptyHint: string
}) {
  return (
    <Field label={label} error={accounts.length === 0 ? emptyHint : undefined}>
      {(id, describedBy) => (
        <Select id={id} value={value} onChange={(e) => onChange(e.target.value)} aria-describedby={describedBy}>
          <option value="">{t('Choose account…')}</option>
          {accounts.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
        </Select>
      )}
    </Field>
  )
}

function DateField({ value, onChange, valid }: { value: string; onChange: (v: string) => void; valid: boolean }) {
  return (
    <Field label={t('Date')} error={valid ? undefined : t('Choose a date.')}>
      {(id, describedBy) => (
        <TextInput id={id} type="date" className="num" value={value} onChange={(e) => onChange(e.target.value)}
          aria-describedby={describedBy} aria-invalid={valid ? undefined : true} />
      )}
    </Field>
  )
}

// ---------- Add / Edit sheet ----------

/** What the form calls an account: "lent" is a regular account marked as money someone owes you. */
type FormKind = AccountKind | 'lent'
const formKind = (a: Account): FormKind => (isLent(a) ? 'lent' : a.kind)

const kindOptions: { value: FormKind; label: string }[] = [
  { value: 'regular', label: 'Regular' },
  { value: 'debt', label: 'Debt' },
  { value: 'lent', label: 'Lent' },
]

function AccountEditorSheet({ open, editing, onClose }: { open: boolean; editing: Account | null; onClose: () => void }) {
  const { data, addAccount, updateAccount } = useStore()

  const [name, setName] = useState(editing?.name ?? '')
  const [icon, setIcon] = useState(editing ? iconName(editing.icon) : 'credit-card')
  const [color, setColor] = useState<Tint | undefined>(editing?.color)
  const [currency, setCurrency] = useState<CurrencyCode>(editing?.currency ?? data.displayCurrency)
  const [kind, setKind] = useState<FormKind>(editing ? formKind(editing) : 'regular')
  // The field holds what the account shows today (not the balance from the day it was added), so it matches the
  // card and can be corrected against the bank. Debts are edited as a positive "owed"; regular balances keep their sign.
  const [shownBalance] = useState<number | null>(() => {
    if (!editing) return null
    const current = balanceOf(data, editing)
    const scale = 10 ** currencyMeta[editing.currency].fractionDigits
    return Math.round((editing.kind === 'debt' ? owed(current) : current) * scale) / scale
  })
  const [balance, setBalance] = useState<number | null>(shownBalance)
  const [balanceText, setBalanceText] = useState(() => (shownBalance === null ? '' : plainNumber(shownBalance)))
  const [convertedFrom, setConvertedFrom] = useState<CurrencyCode | null>(null)
  const [includeInTotal, setIncludeInTotal] = useState(editing?.includeInTotal ?? true)
  const [monthly, setMonthly] = useState<number | null>(editing?.monthlyPayment ?? null)
  const [dueDay, setDueDay] = useState<number | ''>(editing?.dueDay ?? '')

  const trimmedName = name.trim()
  const duplicate = trimmedName !== '' && data.accounts.find((a) => a.id !== editing?.id && sameName(a.name, trimmedName))
  const nameError = duplicate ? t('You already have an account named “{name}”.', { name: duplicate.name }) : undefined

  let balanceError: string | undefined
  if (balance === null) balanceError = balanceText.trim() ? t('Enter a number, like 125,000.') : undefined
  else if (!Number.isFinite(balance) || Math.abs(balance) >= 1e15) balanceError = t('That amount is too large.')
  const monthlyError = monthly !== null && (!Number.isFinite(monthly) || monthly < 0 || monthly >= 1e15) ? t('Enter a number, like 125,000.') : undefined

  const canSave = trimmedName !== '' && !duplicate && !balanceError && !monthlyError
  const whyNot = trimmedName === '' ? t('Give the account a name.') : nameError ?? balanceError ?? monthlyError

  const changeKind = (next: FormKind) => {
    setKind(next)
    // Money someone else is holding usually isn't part of what you can spend.
    if (!editing) setIncludeInTotal(next !== 'lent')
  }

  const changeCurrency = (next: CurrencyCode) => {
    // When editing, a balance typed in the old currency is converted so $180 doesn't become 180 soʻm.
    if (editing && balance !== null && Number.isFinite(balance) && next !== currency) {
      const factor = 10 ** currencyMeta[next].fractionDigits
      const converted = Math.round(convert(data.rates, balance, currency, next) * factor) / factor
      setBalance(converted)
      setBalanceText(plainNumber(converted))
      setConvertedFrom(convertedFrom ?? currency)
    }
    setCurrency(next)
  }

  const save = () => {
    const typed = balance ?? 0
    const target = kind === 'debt' ? -Math.abs(typed) : typed
    // Untouched, the stored opening balance stays exactly as it is; a new figure is what the account must show now.
    const untouched = editing && balance === shownBalance && kind === formKind(editing) && currency === editing.currency
    const fields = {
      name: trimmedName,
      // Keep the stored (possibly SF Symbol) name when the icon wasn't changed.
      icon: editing && iconName(editing.icon) === icon ? editing.icon : icon,
      currency,
      kind: (kind === 'debt' ? 'debt' : 'regular') as AccountKind,
      // Debts live below zero: "owed 2 000 000" is stored as −2 000 000.
      openingBalance: untouched ? editing.openingBalance : editing ? openingBalanceFor(data, editing, target, currency) : target,
      includeInTotal,
      color,
      lent: kind === 'lent' ? true : undefined,
      monthlyPayment: kind === 'debt' && monthly !== null && monthly > 0 ? monthly : undefined,
      dueDay: kind === 'debt' && dueDay !== '' ? dueDay : undefined,
    }
    if (editing) updateAccount({ ...editing, ...fields })
    else addAccount(fields)
  }

  const balanceHint = convertedFrom && convertedFrom !== currency ? t('Converted from {currency} at your rates.', { currency: convertedFrom })
    : editing ? t('If your real balance is different, type it here. Your transactions stay as they are.')
    : undefined

  return (
    <Sheet open={open} title={editing ? t('Edit account') : t('New account')} saveTitle={editing ? t('Save') : t('Add')} canSave={canSave} whyNot={whyNot} onSave={save} onClose={onClose}
      footnote={kind === 'debt'
        ? t('Debts carry a negative balance and pull the total down while counted. Transfers into a debt account pay it off.')
        : kind === 'lent'
          ? t('Money someone owes you. Lending is a transfer into this account and getting it back is a transfer out, so neither counts as spending or income.')
          : t('The balance today. Transactions linked to this account change it from here.')}>
      <Field label={t('Name')} error={nameError}>
        {(id, describedBy) => (
          <TextInput id={id} value={name} placeholder={kind === 'lent' ? t('e.g. Dad') : t('e.g. Humo card')} autoComplete="off" onChange={(e) => setName(e.target.value)}
            aria-describedby={describedBy} aria-invalid={nameError ? true : undefined} data-required-empty={trimmedName === '' ? '' : undefined} />
        )}
      </Field>

      <div className="field">
        <span className="field-label" aria-hidden="true">{t('Kind')}</span>
        <Segmented label={t('Kind')} block options={kindOptions.map((o) => ({ ...o, label: t(o.label) }))} value={kind} onChange={changeKind} />
      </div>

      <div className="field">
        <span className="field-label" aria-hidden="true">{t('Icon')}</span>
        <IconPicker icons={accountIcons} value={icon} onChange={setIcon} label={t('Icon')} />
      </div>

      <div className="field">
        <span className="field-label" aria-hidden="true">{t('Colour')}</span>
        <ColorPicker colors={accountColors} value={color} onChange={setColor} label={t('Colour')}
          autoColor={kind === 'debt' ? 'var(--expense)' : 'var(--accent)'} />
      </div>

      <Field label={t('Currency')}>
        {(id) => <CurrencySelect id={id} value={currency} onChange={changeCurrency} />}
      </Field>

      <Field label={kind === 'debt' ? t('Amount owed') : kind === 'lent' ? t('Amount owed to you') : t('Current balance')} hint={balanceHint} error={balanceError}>
        {(id, describedBy) => (
          <AmountInput id={id} value={balance} onChange={setBalance} onInput={(e) => setBalanceText(e.currentTarget.value)}
            aria-describedby={describedBy} aria-invalid={balanceError ? true : undefined} />
        )}
      </Field>

      {kind === 'debt' && (
        <div className="grid" style={{ gridTemplateColumns: 'minmax(0, 3fr) minmax(0, 2fr)', gap: 12 }}>
          <Field label={t('Monthly payment')} error={monthlyError}>
            {(id, describedBy) => (
              <AmountInput id={id} value={monthly} onChange={setMonthly} placeholder={t('Optional')}
                aria-describedby={describedBy} aria-invalid={monthlyError ? true : undefined} />
            )}
          </Field>
          <Field label={t('Due each month')}>
            {(id) => (
              <Select id={id} value={dueDay} onChange={(e) => setDueDay(e.target.value === '' ? '' : Number(e.target.value))}>
                <option value="">{t('No set day')}</option>
                {Array.from({ length: 31 }, (_, i) => i + 1).map((d) => <option key={d} value={d}>{t('Day {n}', { n: d })}</option>)}
              </Select>
            )}
          </Field>
        </div>
      )}

      <Switch checked={includeInTotal} onChange={setIncludeInTotal} label={t('Count in total balance')} />
    </Sheet>
  )
}
