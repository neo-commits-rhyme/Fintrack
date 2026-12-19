import { useState } from 'react'
import { useStore } from '../state/store'
import {
  budgetStatus, categoryMeta, expenseCategories, inDisplay, money, monthName, plainNumber, spentThisMonth,
  unbudgetedCategories, unbudgetedSpending, type Budget, type Category, type CurrencyCode,
} from '../core'
import {
  AmountInput, Button, Card, CategoryBadge, CategorySelect, ConfirmDialog, CurrencySelect, EmptyState, Field, Menu, Page,
  ProgressBar, Sheet, SheetSection,
} from '../ui'
import { t } from '../i18n'
import { categoryLabel } from '../i18n/labels'

// ---------- Amount validation (shared with Goals) ----------

/** Amounts at or above this are rejected: beyond it doubles lose cents and the Mac app's formatters misbehave. */
export const MAX_AMOUNT = 1e15

/** Why an amount can't be saved, or null when it's fine. `null` input means "empty" and is handled by the caller. */
export function amountProblem(value: number | null, allowZero = false): string | null {
  if (value === null) return null
  if (!Number.isFinite(value)) return t('Enter a valid number.')
  if (allowZero ? value < 0 : value <= 0) return allowZero ? t('Can’t be negative.') : t('Enter an amount greater than zero.')
  if (value >= MAX_AMOUNT) return t('That amount is too large.')
  return null
}

export function isValidAmount(value: number | null, allowZero = false): value is number {
  return value !== null && amountProblem(value, allowZero) === null
}

/** Labelled AmountInput that shows a field error for unparseable, non-positive or oversized amounts. */
export function AmountField({ label, value, onChange, allowZero, placeholder, hint }: {
  label: string; value: number | null; onChange: (v: number | null) => void; allowZero?: boolean; placeholder?: string; hint?: string
}) {
  const [raw, setRaw] = useState(() => plainNumber(value))
  const [focused, setFocused] = useState(false)
  // Don't flag half-typed input ("0" on the way to "0.5", a lone "-" or ".") until the user leaves the field.
  const midTyping = focused && (value === 0 || /^\s*[-.,]\s*$/.test(raw))
  let error: string | undefined
  if (!midTyping) {
    if (value === null) error = raw.trim() !== '' ? t('Enter a number.') : undefined
    else error = amountProblem(value, allowZero) ?? undefined
  }
  return (
    <Field label={label} hint={hint} error={error}>
      {(id, describedBy) => (
        <AmountInput
          id={id}
          value={value}
          onChange={onChange}
          placeholder={placeholder}
          aria-describedby={describedBy}
          aria-invalid={error ? true : undefined}
          onInput={(e) => setRaw(e.currentTarget.value)}
          onFocus={() => setFocused(true)}
          onBlur={() => setFocused(false)}
        />
      )}
    </Field>
  )
}

// ---------- Screen ----------

/** `n` remounts the sheet on every open so its fields start fresh; `open` lets it close in place so focus returns. */
interface EditorState { open: boolean; budget: Budget | null; n: number; category?: Category }

export function BudgetsScreen() {
  const { data, now, deleteBudget } = useStore()
  const [editor, setEditor] = useState<EditorState>({ open: false, budget: null, n: 0 })
  const [deleting, setDeleting] = useState<{ open: boolean; budget: Budget | null }>({ open: false, budget: null })

  const unbudgeted = unbudgetedCategories(data)
  const allBudgeted = unbudgeted.length === 0
  const openEditor = (budget: Budget | null, category?: Category) => setEditor((e) => ({ open: true, budget, n: e.n + 1, category }))
  const addHelp = allBudgeted ? t('Every expense category already has a budget') : t('Set a monthly limit for a category')

  return (
    <Page
      title={t('Budgets')}
      subtitle={`${monthName(now)} ${now.getFullYear()}`}
      actions={
        <span title={addHelp}>
          <Button icon="plus" disabled={allBudgeted} title={addHelp} onClick={() => openEditor(null)}>{t('New budget')}</Button>
        </span>
      }
    >
      {data.budgets.length === 0 ? (
        <Card>
          <EmptyState
            icon="chart-pie"
            title={t('No budgets yet')}
            message={t('Pick a category and set a monthly limit. Fintrack counts every expense against it and starts over on the 1st.')}
          >
            <Button variant="primary" icon="plus" onClick={() => openEditor(null)} style={{ marginBlockStart: 6 }}>{t('Create a budget')}</Button>
          </EmptyState>
        </Card>
      ) : null}
      {data.budgets.length > 0 && (
        <>
          <SummaryCard />
          <div className="grid grid-auto-300">
            {data.budgets.map((b) => (
              <BudgetCard key={b.id} budget={b} onEdit={() => openEditor(b)} onDelete={() => setDeleting({ open: true, budget: b })} />
            ))}
          </div>
        </>
      )}
      <UnbudgetedCard onSetLimit={(category) => openEditor(null, category)} />

      {editor.n > 0 && (
        <BudgetEditorSheet
          key={editor.n}
          open={editor.open}
          budget={editor.budget}
          preset={editor.category}
          onClose={() => setEditor((e) => ({ ...e, open: false }))}
        />
      )}

      <ConfirmDialog
        open={deleting.open}
        title={deleting.budget ? t('Delete the {category} budget?', { category: categoryLabel(deleting.budget.category) }) : t('Delete budget?')}
        message={t('Only the monthly limit is removed. Your transactions are kept.')}
        confirmTitle={t('Delete budget')}
        onConfirm={() => { if (deleting.budget) deleteBudget(deleting.budget.id) }}
        onClose={() => setDeleting((d) => ({ ...d, open: false }))}
      />
    </Page>
  )
}

// ---------- Summary ----------

function SummaryCard() {
  const { data, now } = useStore()
  const dc = data.displayCurrency
  let totalBudgeted = 0
  let totalSpent = 0
  // Sum per-budget remainders so an overspent category can't "donate" its deficit to categories that still have room.
  let totalLeft = 0
  let overCount = 0
  for (const b of data.budgets) {
    const s = budgetStatus(data, b, now)
    totalBudgeted += inDisplay(data, b.limit, b.currency)
    totalSpent += inDisplay(data, s.spent, b.currency)
    totalLeft += inDisplay(data, s.remaining, b.currency)
    if (s.isOver) overCount += 1
  }
  const fraction = totalBudgeted > 0 ? totalSpent / totalBudgeted : 0
  const overPlan = totalSpent > totalBudgeted

  return (
    <Card>
      <div className="stack-tight" style={{ gap: 12 }}>
        <div className="row" style={{ justifyContent: 'space-between', minHeight: 26 }}>
          <span className="caption">{t('Spent this month')}</span>
          {overCount > 0 && <span className="chip chip-expense">{t('{n} over budget', { n: overCount })}</span>}
        </div>
        <div className="row row-wrap" style={{ alignItems: 'baseline', gap: '2px 8px' }}>
          <span className="stat-number" style={{ overflowWrap: 'anywhere' }}>{money(totalSpent, dc)}</span>
          <span className="caption num">{t('of {amount} budgeted', { amount: money(totalBudgeted, dc) })}</span>
        </div>
        <ProgressBar fraction={fraction} label={t('Spent of total monthly budget')} />
        {overPlan
          ? <span className="caption num semibold expense">{t('{amount} over the monthly plan', { amount: money(totalSpent - totalBudgeted, dc) })}</span>
          : <span className="caption num">{t('{amount} left in your budgets', { amount: money(totalLeft, dc) })}</span>}
      </div>
    </Card>
  )
}

// ---------- Spending without a budget ----------

/** What went out this month in categories with no limit, so a page of healthy budgets can't hide the real spending. */
function UnbudgetedCard({ onSetLimit }: { onSetLimit: (category: Category) => void }) {
  const { data, now } = useStore()
  const dc = data.displayCurrency
  const rows = unbudgetedSpending(data, now)
  if (rows.length === 0) return null
  const total = rows.reduce((sum, row) => sum + row.amount, 0)
  const top = rows.slice(0, 4)

  return (
    <Card>
      <div className="stack-tight" style={{ gap: 12 }}>
        <div className="stack-tight" style={{ gap: 2 }}>
          <span className="caption">{t('Spent outside your budgets this month')}</span>
          <span className="stat-number" style={{ overflowWrap: 'anywhere' }}>{money(total, dc)}</span>
        </div>
        <div className="list">
          {top.map((row) => (
            <div key={row.category} className="unbudgeted-row">
              <CategoryBadge category={row.category} size={34} />
              <span className="grow stack-tight" style={{ gap: 0 }}>
                <span className="row-title">{categoryLabel(row.category)}</span>
                <span className="micro muted num">{money(row.amount, dc)}</span>
              </span>
              <Button size="sm" icon="plus" onClick={() => onSetLimit(row.category)}
                aria-label={t('Set a limit for {category}', { category: categoryLabel(row.category) })}>{t('Limit')}</Button>
            </div>
          ))}
        </div>
        {rows.length > top.length && (
          <span className="micro faint">{t('+ {n} smaller category|+ {n} smaller categories', { n: rows.length - top.length })}</span>
        )}
      </div>
    </Card>
  )
}

// ---------- Budget card ----------

function BudgetCard({ budget, onEdit, onDelete }: { budget: Budget; onEdit: () => void; onDelete: () => void }) {
  const { data, now } = useStore()
  const s = budgetStatus(data, budget, now)
  const meta = categoryMeta[budget.category]
  const name = categoryLabel(budget.category)

  return (
    <Card tint={s.isOver ? 'expense' : undefined}>
      <div className="stack-tight" style={{ gap: 14 }}>
        <div className="row" style={{ gap: 10 }}>
          <CategoryBadge category={budget.category} />
          <h2 className="grow truncate" style={{ fontSize: 'var(--text-body)' }}>{name}</h2>
          <Menu
            size="sm"
            label={t('Options for {category}', { category: name })}
            items={[
              { label: t('Edit budget'), icon: 'pencil', onSelect: onEdit },
              { label: t('Delete budget'), icon: 'trash', danger: true, onSelect: onDelete },
            ]}
          />
        </div>

        <div className="stat-number truncate">{money(s.spent, budget.currency)}</div>

        <ProgressBar fraction={s.fraction} tint={`var(--tint-${meta.tint})`} label={t('{category} budget', { category: name })} />

        <div className="row row-wrap" style={{ justifyContent: 'space-between', alignItems: 'baseline', gap: '2px 12px' }}>
          <span className="caption num">{t('of {amount}', { amount: money(s.limit, budget.currency) })}</span>
          {s.isOver
            ? <span className="num semibold expense" style={{ fontSize: 'var(--text-caption)' }}>{t('Over by {amount}', { amount: money(s.spent - s.limit, budget.currency) })}</span>
            : <span className="caption num">{t('{amount} left', { amount: money(s.remaining, budget.currency) })}</span>}
        </div>
      </div>
    </Card>
  )
}

// ---------- Add / edit sheet ----------

function BudgetEditorSheet({ open, budget, preset, onClose }: { open: boolean; budget: Budget | null; preset?: Category; onClose: () => void }) {
  const { data, now, addBudget, updateBudget } = useStore()

  // Frozen at open: unbudgeted categories, plus the budget's own category when editing, in canonical order.
  const [categories] = useState<Category[]>(() => {
    const free = unbudgetedCategories(data)
    if (!budget) return free
    const allowed = new Set<Category>([...free, budget.category])
    return expenseCategories.filter((c) => allowed.has(c))
  })
  // A new budget starts on the category asked for, else on the unbudgeted one that cost the most this month.
  const [category, setCategory] = useState<Category>(() => {
    if (budget) return budget.category
    const wanted = [preset, ...unbudgetedSpending(data, now).map((row) => row.category)].find((c) => c && categories.includes(c))
    return wanted ?? categories[0] ?? 'other'
  })
  const [limit, setLimit] = useState<number | null>(budget?.limit ?? null)
  const [currency, setCurrency] = useState<CurrencyCode>(budget?.currency ?? data.displayCurrency)

  const canSave = isValidAmount(limit)
  const spent = spentThisMonth(data, category, currency, now)

  const save = () => {
    if (!isValidAmount(limit)) return
    if (budget) updateBudget({ ...budget, category, limit, currency })
    else addBudget({ category, limit, currency })
  }

  return (
    <Sheet
      open={open}
      title={budget ? t('Edit budget') : t('New budget')}
      saveTitle={budget ? t('Save') : t('Add budget')}
      canSave={canSave}
      onSave={save}
      onClose={onClose}
    >
      <SheetSection>
        <Field label={t('Category')}>
          {(id) => <CategorySelect id={id} value={category} onChange={setCategory} categories={categories} />}
        </Field>
        <AmountField label={t('Monthly limit')} value={limit} onChange={setLimit} />
        <Field label={t('Currency')} hint={t('Spending in other currencies counts toward the limit at your saved rates.')}>
          {(id) => <CurrencySelect id={id} value={currency} onChange={setCurrency} />}
        </Field>
      </SheetSection>
      <SheetSection>
        <div className="row row-wrap" style={{ justifyContent: 'space-between', gap: '2px 12px' }}>
          <span className="caption" style={{ color: 'var(--text)' }}>{t('Spent so far this month')}</span>
          <span className="caption num">{money(spent, currency)}</span>
        </div>
      </SheetSection>
    </Sheet>
  )
}
