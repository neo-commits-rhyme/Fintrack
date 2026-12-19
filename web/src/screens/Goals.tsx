import { useState } from 'react'
import { useStore } from '../state/store'
import {
  addMonths, balanceOf, convert, daysBetween, findAccount, fromDateInputValue, goalFraction, goalIcons, goalIsComplete, goalRemaining, isEveryday, liveGoal, money,
  monthsBetween, parseISO, startOfDay, toDateInputValue, toISO, type CurrencyCode, type Goal,
} from '../core'
import {
  Button, Card, ConfirmDialog, CurrencySelect, EmptyState, Field, Icon, IconPicker, Menu, Page, Ring, Select, Sheet, SheetSection,
  Switch, TextInput, iconName,
} from '../ui'
import { AmountField, isValidAmount } from './Budgets'
import { t } from '../i18n'

/** Incomplete goals first (closest deadline, then name); reached goals last. */
function sortedGoals(goals: Goal[]): Goal[] {
  const due = (g: Goal) => (g.deadline ? parseISO(g.deadline).getTime() : Number.POSITIVE_INFINITY)
  return [...goals].sort((a, b) => {
    const ac = goalIsComplete(a), bc = goalIsComplete(b)
    if (ac !== bc) return ac ? 1 : -1
    const ad = due(a), bd = due(b)
    if (ad !== bd) return ad < bd ? -1 : 1
    return a.name.localeCompare(b.name, undefined, { sensitivity: 'base' })
  })
}

/** "Overdue" / "Due today" / "N months left" / "N days left". Months only once a whole calendar month and ≥ 28 days remain. */
function deadlineInfo(deadline: string, now: Date): { label: string; overdue: boolean } {
  const today = startOfDay(now)
  const due = startOfDay(parseISO(deadline))
  if (due < today) return { label: t('Overdue'), overdue: true }
  const days = daysBetween(today, due)
  if (days === 0) return { label: t('Due today'), overdue: false }
  const months = monthsBetween(today, due)
  if (days >= 28 && months >= 1) return { label: t('{n} month left|{n} months left', { n: months }), overdue: false }
  return { label: t('{n} day left|{n} days left', { n: days }), overdue: false }
}

interface SheetState { open: boolean; goal: Goal | null; n: number }

export function GoalsScreen() {
  const { data, deleteGoal } = useStore()
  const [editor, setEditor] = useState<SheetState>({ open: false, goal: null, n: 0 })
  const [funding, setFunding] = useState<SheetState>({ open: false, goal: null, n: 0 })
  const [deleting, setDeleting] = useState<{ open: boolean; goal: Goal | null }>({ open: false, goal: null })

  const openEditor = (goal: Goal | null) => setEditor((e) => ({ open: true, goal, n: e.n + 1 }))
  const openFunding = (goal: Goal) => setFunding((f) => ({ open: true, goal, n: f.n + 1 }))
  // Cards show progress as of now (a linked goal follows its account); the sheets get the stored goal.
  const stored = (id: string) => data.goals.find((g) => g.id === id) ?? null
  const goals = sortedGoals(data.goals.map((g) => liveGoal(data, g)))

  return (
    <Page
      title={t('Goals')}
      actions={<Button icon="plus" onClick={() => openEditor(null)}>{t('New goal')}</Button>}
    >
      {data.goals.length === 0 ? (
        <Card>
          <EmptyState
            icon="target"
            title={t('No goals yet')}
            message={t('Create a goal, like a trip or a laptop, then add funds when you set money aside.')}
          />
        </Card>
      ) : (
        <div className="grid grid-auto-320">
          {goals.map((g) => (
            <GoalCard
              key={g.id}
              goal={g}
              onAddFunds={() => openFunding(g)}
              onEdit={() => openEditor(stored(g.id))}
              onDelete={() => setDeleting({ open: true, goal: g })}
            />
          ))}
        </div>
      )}

      {editor.n > 0 && (
        <GoalEditorSheet key={`e${editor.n}`} open={editor.open} goal={editor.goal} onClose={() => setEditor((e) => ({ ...e, open: false }))} />
      )}
      {funding.n > 0 && funding.goal && (
        <GoalFundsSheet key={`f${funding.n}`} open={funding.open} goal={funding.goal} onClose={() => setFunding((f) => ({ ...f, open: false }))} />
      )}

      <ConfirmDialog
        open={deleting.open}
        title={deleting.goal ? t('Delete “{name}”?', { name: deleting.goal.name }) : t('Delete goal?')}
        message={deleting.goal
          ? t('This removes the goal and its {amount} of tracked progress. Your transactions are not affected.', { amount: money(deleting.goal.saved, deleting.goal.currency) })
          : ''}
        confirmTitle={t('Delete goal')}
        onConfirm={() => { if (deleting.goal) deleteGoal(deleting.goal.id) }}
        onClose={() => setDeleting((d) => ({ ...d, open: false }))}
      />
    </Page>
  )
}

// ---------- Goal card ----------

function GoalCard({ goal, onAddFunds, onEdit, onDelete }: { goal: Goal; onAddFunds: () => void; onEdit: () => void; onDelete: () => void }) {
  const { data, now } = useStore()
  const complete = goalIsComplete(goal)
  // Progress read from an account can't be topped up by hand; say where it comes from instead.
  const linked = findAccount(data, goal.accountID)
  const deadline = !complete && goal.deadline ? deadlineInfo(goal.deadline, now) : null

  return (
    <Card className="stack">
      <div className="row" style={{ alignItems: 'flex-start', gap: 16 }}>
        <Ring fraction={goalFraction(goal)} color={complete ? 'var(--income)' : 'var(--accent)'} label={goal.name} />
        <div className="grow stack-tight" style={{ gap: 4 }}>
          <div className="row" style={{ gap: 7 }}>
            <span className="muted" style={{ display: 'inline-flex', flex: 'none' }}>
              <Icon name={iconName(goal.icon)} size={15} strokeWidth={2} />
            </span>
            <h2 className="clamp-2 grow" style={{ fontSize: 'var(--text-body)', lineHeight: 1.25 }}>{goal.name}</h2>
            <div style={{ flex: 'none', marginBlock: -8, marginInlineEnd: -6 }}>
              <Menu
                size="sm"
                label={t('Options for {name}', { name: goal.name })}
                items={[
                  { label: t('Edit goal'), icon: 'pencil', onSelect: onEdit },
                  { label: t('Delete goal…'), icon: 'trash', danger: true, onSelect: onDelete },
                ]}
              />
            </div>
          </div>
          <div className="stat-number" style={{ overflowWrap: 'anywhere' }}>{money(goal.saved, goal.currency)}</div>
          <span className="micro muted num">
            {complete
              ? t('of {target}', { target: money(goal.target, goal.currency) })
              : t('of {target} · {amount} to go', { target: money(goal.target, goal.currency), amount: money(goalRemaining(goal), goal.currency) })}
          </span>
          {complete && (
            <span className="chip chip-income" style={{ alignSelf: 'flex-start', marginBlockStart: 3 }}>
              <Icon name="check" size={13} strokeWidth={2} />{t('Reached')}
            </span>
          )}
          {deadline && (
            <span className={`chip ${deadline.overdue ? 'chip-expense' : 'chip-neutral'}`} style={{ alignSelf: 'flex-start', marginBlockStart: 3 }}>
              {deadline.label}
            </span>
          )}
        </div>
      </div>

      {/* Footer pinned to the bottom so cards in a row line up regardless of chips or wrapping. */}
      {(linked || !complete) && (
        <div className="row" style={{ marginBlockStart: 'auto' }}>
          {linked
            ? <span className="micro muted truncate">{t('Follows {account}', { account: linked.name })}</span>
            : <Button size="sm" onClick={onAddFunds}>{t('Add funds')}</Button>}
        </div>
      )}
    </Card>
  )
}

// ---------- Add funds sheet ----------

function GoalFundsSheet({ open, goal: initial, onClose }: { open: boolean; goal: Goal; onClose: () => void }) {
  const { data, addFunds } = useStore()
  // Read the live goal so the footnote stays right if it changes underneath; fall back to the captured one.
  const goal = data.goals.find((g) => g.id === initial.id) ?? initial
  const [amount, setAmount] = useState<number | null>(null)
  const [currency, setCurrency] = useState<CurrencyCode>(goal.currency)

  const canSave = isValidAmount(amount)
  const converted = convert(data.rates, amount ?? 0, currency, goal.currency)

  return (
    <Sheet
      open={open}
      title={t('Add funds to {name}', { name: goal.name })}
      saveTitle={t('Add')}
      canSave={canSave}
      onSave={() => { if (isValidAmount(amount)) addFunds(goal.id, amount, currency) }}
      onClose={onClose}
      footnote={<span className="num">{t('Currently {saved} of {target} saved.', { saved: money(goal.saved, goal.currency), target: money(goal.target, goal.currency) })}</span>}
    >
      <SheetSection>
        <AmountField label={t('Amount')} value={amount} onChange={setAmount} />
        <Field label={t('Currency')}>
          {(id) => <CurrencySelect id={id} value={currency} onChange={setCurrency} />}
        </Field>
        {currency !== goal.currency && (
          <p className="caption num">{t('= {amount} in {currency}', { amount: money(converted, goal.currency), currency: goal.currency })}</p>
        )}
      </SheetSection>
    </Sheet>
  )
}

// ---------- Add / edit goal sheet ----------

function GoalEditorSheet({ open, goal, onClose }: { open: boolean; goal: Goal | null; onClose: () => void }) {
  const { data, now, addGoal, updateGoal } = useStore()
  const today = startOfDay(now)
  const originalDeadline = goal?.deadline ? toDateInputValue(parseISO(goal.deadline)) : null

  const [name, setName] = useState(goal?.name ?? '')
  const [icon, setIcon] = useState(goal ? iconName(goal.icon) : 'star')
  const [target, setTarget] = useState<number | null>(goal?.target ?? null)
  const [saved, setSaved] = useState<number | null>(goal?.saved ?? null)
  const [currency, setCurrency] = useState<CurrencyCode>(goal?.currency ?? data.displayCurrency)
  // '' = progress entered by hand; otherwise the account whose balance is the progress.
  const [accountID, setAccountID] = useState(() => (findAccount(data, goal?.accountID) ? goal?.accountID ?? '' : ''))
  const savingsAccounts = data.accounts.filter((a) => isEveryday(a) || a.id === accountID)
  const linked = findAccount(data, accountID)
  const linkedSaved = linked ? Math.max(0, convert(data.rates, balanceOf(data, linked), linked.currency, currency)) : null
  const [hasDeadline, setHasDeadline] = useState(goal?.deadline != null)
  const [dateText, setDateText] = useState(originalDeadline ?? toDateInputValue(addMonths(today, 3)))

  const trimmed = name.trim()
  const date = fromDateInputValue(dateText)
  // A new date must be today or later; an existing (possibly overdue) deadline may be kept as is.
  const dateError = !hasDeadline ? undefined
    : !date ? t('Pick a date.')
    : date < today && dateText !== originalDeadline ? t('Pick today or a later date.')
    : undefined
  const savedOK = goal == null || linked !== undefined || saved === null || isValidAmount(saved, true)
  const canSave = trimmed !== '' && isValidAmount(target) && savedOK && !dateError

  const changeCurrency = (next: CurrencyCode) => {
    // Editing: keep the amounts meaningful (2 400 USD becomes ~29M soʻm, not "2 400 soʻm").
    // Creating: leave what the user typed alone — they're choosing the unit for it.
    if (goal) {
      if (target !== null) setTarget(convert(data.rates, target, currency, next))
      if (saved !== null) setSaved(convert(data.rates, saved, currency, next))
    }
    setCurrency(next)
  }

  const save = () => {
    if (!canSave || !isValidAmount(target)) return
    const next: Omit<Goal, 'id'> = {
      name: trimmed,
      icon,
      target,
      // A linked goal also stores where it stood, for the Mac app and in case the account is deleted.
      saved: linkedSaved ?? Math.max(0, saved ?? goal?.saved ?? 0),
      currency,
    }
    if (linked) next.accountID = linked.id
    if (hasDeadline && date) next.deadline = toISO(startOfDay(date))
    if (goal) {
      const updated: Goal = { ...goal, ...next }
      if (!next.deadline) delete updated.deadline
      if (!next.accountID) delete updated.accountID
      updateGoal(updated)
    } else {
      addGoal(next)
    }
  }

  return (
    <Sheet open={open} title={goal ? t('Edit goal') : t('New goal')} canSave={canSave} onSave={save} onClose={onClose}>
      <SheetSection>
        <Field label={t('Name')}>
          {(id) => (
            <TextInput id={id} value={name} onChange={(e) => setName(e.target.value)} placeholder={t('e.g. Emergency fund')} autoComplete="off" />
          )}
        </Field>
        <div className="field">
          <span className="field-label" aria-hidden="true">{t('Icon')}</span>
          <IconPicker icons={goalIcons} value={icon} onChange={setIcon} label={t('Icon')} />
        </div>
      </SheetSection>

      <SheetSection>
        <AmountField label={t('Target')} value={target} onChange={setTarget} placeholder={t('Amount to save')} />
        <Field label={t('Currency')}>
          {(id) => <CurrencySelect id={id} value={currency} onChange={changeCurrency} />}
        </Field>
      </SheetSection>

      {(savingsAccounts.length > 0 || goal) && <SheetSection>
        {savingsAccounts.length > 0 && (
          <Field label={t('Progress')}
            hint={linkedSaved !== null
              ? t('Saved so far is this account’s balance: {amount}.', { amount: money(linkedSaved, currency) })
              : t('Pick the account you save in and the goal keeps itself up to date.')}>
            {(id, describedBy) => (
              <Select id={id} value={linked ? accountID : ''} aria-describedby={describedBy} onChange={(e) => {
                const next = findAccount(data, e.target.value)
                setAccountID(next?.id ?? '')
                // A new goal for an account is normally counted in that account's currency.
                if (next && !goal && target === null) setCurrency(next.currency)
              }}>
                <option value="">{t('I’ll enter it myself')}</option>
                {savingsAccounts.map((a) => <option key={a.id} value={a.id}>{t('Follow {account}', { account: a.name })}</option>)}
              </Select>
            )}
          </Field>
        )}
        {goal && !linked && <AmountField label={t('Saved so far')} value={saved} onChange={setSaved} allowZero />}
      </SheetSection>}

      <SheetSection>
        <Switch checked={hasDeadline} onChange={setHasDeadline} label={t('Deadline')} />
        {hasDeadline && (
          <Field label={t('Date')} error={dateError}>
            {(id, describedBy) => (
              <TextInput
                id={id}
                type="date"
                value={dateText}
                min={toDateInputValue(today)}
                onChange={(e) => setDateText(e.target.value)}
                aria-describedby={describedBy}
                aria-invalid={dateError ? true : undefined}
              />
            )}
          </Field>
        )}
      </SheetSection>
    </Sheet>
  )
}
