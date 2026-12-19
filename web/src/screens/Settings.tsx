import { useId, useRef, useState, type ChangeEvent, type ReactNode } from 'react'
import { useStore, type Appearance } from '../state/store'
import type { SyncStatus } from '../state/syncRunner'
import {
  CURRENCIES, DataFormatError, headlineBalance, money, parseAppData, serializeAppData, writeXlsx,
  type AppData, type CurrencyCode,
} from '../core'
import {
  BrandMark, Button, Card, ConfirmDialog, Icon, Page, Segmented, Select, iconName, toSFSymbol } from '../ui'
import { downloadFile, shareFile, XLSX_TYPE } from '../export/deliver'
import { buildSheets, exportFileName, sheetAsText } from '../export/workbook'
import { LANGUAGES, t } from '../i18n'
import { currencyName } from '../i18n/labels'

const appearanceOptions: { value: Appearance; label: string }[] = [
  { value: 'system', label: 'System' },
  { value: 'light', label: 'Light' },
  { value: 'dark', label: 'Dark' },
]

/** Renders a translated sentence with a piece of markup in place of its `{slot}` placeholder. */
function withSlot(text: string, slot: string, node: ReactNode): ReactNode {
  const at = text.indexOf(`{${slot}}`)
  if (at < 0) return text
  return <>{text.slice(0, at)}{node}{text.slice(at + slot.length + 2)}</>
}

export function SettingsScreen() {
  const { data, appearance, setAppearance, language, setLanguage, setDisplayCurrency, resetToSampleData, eraseAll, replaceAll, inTelegram, sync, syncNow } = useStore()
  const dc = data.displayCurrency

  const [confirmingSample, setConfirmingSample] = useState(false)
  const [confirmingErase, setConfirmingErase] = useState(false)
  const [confirmingUpload, setConfirmingUpload] = useState(false)
  const [pendingImport, setPendingImport] = useState<AppData | null>(null)
  const [importError, setImportError] = useState<string | null>(null)
  const [notice, setNotice] = useState<string | null>(null)
  const fileInput = useRef<HTMLInputElement>(null)
  const currencyId = useId()

  // The Mac app stores SF Symbol names, so write those back.
  const exportText = () => serializeAppData({
    ...data,
    accounts: data.accounts.map((a) => ({ ...a, icon: toSFSymbol(a.icon) })),
    goals: data.goals.map((g) => ({ ...g, icon: toSFSymbol(g.icon) })),
  })

  // Telegram's in-app browser does not reliably save downloads, so there the file's text is copied instead.
  const copyJSON = async () => {
    setImportError(null)
    try {
      await navigator.clipboard.writeText(exportText())
      setNotice(t('Copied. Paste it into a file named fintrack.json to use it in the Mac app.'))
    } catch {
      setNotice(null)
      setImportError(t('Couldn’t copy to the clipboard.'))
    }
  }

  const exportJSON = () => downloadFile('fintrack.json', 'application/json', exportText())

  const exportExcel = async () => {
    setImportError(null)
    setNotice(null)
    const sheets = buildSheets(data)
    const name = exportFileName('xlsx')
    const file = writeXlsx(sheets)
    if (!inTelegram) return downloadFile(name, XLSX_TYPE, file)
    if (await shareFile(name, XLSX_TYPE, file) !== 'unavailable') return
    // No way to hand over a file here: copy the transactions, which paste as a table.
    try {
      await navigator.clipboard.writeText(sheetAsText(sheets[0]))
      setNotice(t('This Telegram can’t save files, so your transactions were copied as a table. Paste them into Excel or Google Sheets.'))
    } catch {
      setImportError(t('Couldn’t copy to the clipboard.'))
    }
  }

  const onFile = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0]
    // Clear so picking the same file again still fires a change.
    e.target.value = ''
    if (!file) return
    setImportError(null)
    setNotice(null)
    try {
      const parsed = parseAppData(JSON.parse(await file.text()))
      setPendingImport({
        ...parsed,
        accounts: parsed.accounts.map((a) => ({ ...a, icon: iconName(a.icon) })),
        goals: parsed.goals.map((g) => ({ ...g, icon: iconName(g.icon) })),
      })
    } catch (err) {
      if (err instanceof DataFormatError || err instanceof SyntaxError) setImportError(t('That file isn’t a Fintrack data file.'))
      else setImportError(t('That file couldn’t be read.'))
    }
  }

  const importSummary = pendingImport
    ? [
        t('{n} transaction|{n} transactions', { n: pendingImport.transactions.length }),
        t('{n} account|{n} accounts', { n: pendingImport.accounts.length }),
        t('{n} budget|{n} budgets', { n: pendingImport.budgets.length }),
        t('{n} goal|{n} goals', { n: pendingImport.goals.length }),
      ].join(', ')
    : ''

  return (
    <Page title={t('Settings')}>
      <div className="settings">
        <Group title={t('General')}>
          <div className="settings-row settings-row-stack">
            <RowHead icon="globe" title={t('Language')} />
            {/* Each language is written in itself, so it can be found whatever is showing now. */}
            <Segmented block label={t('Language')} options={LANGUAGES} value={language} onChange={setLanguage} />
          </div>
          <div className="settings-row settings-row-stack">
            <RowHead icon="sun-moon" title={t('Appearance')} />
            <Segmented block label={t('Appearance')} options={appearanceOptions.map((o) => ({ ...o, label: t(o.label) }))} value={appearance} onChange={setAppearance} />
          </div>
        </Group>

        <Group title={t('Currency')} note={t('Fintrack never fetches rates from the internet. Every conversion uses the rates you set.')}>
          <div className="settings-row settings-row-stack">
            <span className="settings-row-head">
              <RowIcon name="circle-dollar-sign" />
              <label className="settings-title" htmlFor={currencyId}>{t('Display currency')}</label>
            </span>
            <Select id={currencyId} value={dc} onChange={(e) => setDisplayCurrency(e.target.value as CurrencyCode)}>
              {CURRENCIES.map((c) => <option key={c} value={c}>{c} ({currencyName(c)})</option>)}
            </Select>
            <span className="settings-detail">
              {withSlot(t('Example: your balance is {amount}'), 'amount',
                <span className="semibold num" style={{ color: 'var(--text)' }}>{money(headlineBalance(data), dc)}</span>)}
            </span>
          </div>
          <button type="button" className="settings-row" onClick={() => { location.hash = '#/converter' }}>
            <RowIcon name="arrow-left-right" />
            <span className="settings-text">
              <span className="settings-title">{t('Exchange rates')}</span>
              {(['USD', 'EUR'] as const).map((code) => (
                <span key={code} className="settings-detail num">1 {code} = {money(data.rates[code], 'UZS')}</span>
              ))}
            </span>
            <Icon name="chevron-right" size={18} strokeWidth={2} className="settings-chevron" />
          </button>
        </Group>

        {inTelegram && (
          <Group title={t('Telegram sync')}
            note={sync.available
              ? t('Your data is saved on this device and mirrored to your Telegram account’s cloud storage, so it follows you to Telegram on your other devices. If two devices change it while one is offline, the later change wins.')
              : t('This version of Telegram has no cloud storage, so your data stays on this device. Update Telegram to sync between devices.')}>
            {sync.available ? (
              <>
                <div className="settings-row">
                  <RowIcon name="refresh-cw" />
                  <span className="settings-text">
                    <span className="settings-title num" role="status" style={{ color: sync.phase === 'error' ? 'var(--expense)' : undefined }}>{syncLine(sync)}</span>
                  </span>
                  <Button size="sm" disabled={sync.phase === 'syncing'} onClick={() => syncNow()}>{t('Sync now')}</Button>
                </div>
                {sync.incomplete && (
                  <button type="button" className="settings-row" onClick={() => setConfirmingUpload(true)}>
                    <RowIcon name="upload" />
                    <span className="settings-text">
                      <span className="settings-title">{t('Upload this device’s data')}</span>
                      <span className="settings-detail">{t('Another device may have stopped halfway through saving. If this keeps happening, replace the cloud copy with what is on this device.')}</span>
                    </span>
                  </button>
                )}
              </>
            ) : (
              <div className="settings-row">
                <RowIcon name="refresh-cw" />
                <span className="settings-text">
                  <span className="settings-title">{t('Not synced yet')}</span>
                </span>
              </div>
            )}
          </Group>
        )}

        <Group title={t('Data')}
          note={inTelegram
            ? t('Export JSON is a full backup. The Mac app and this app can both open it.')
            // A phone has no use for a Mac folder path: one line there, the full instructions in a browser.
            : withSlot(
              t('Your data lives only in this browser. Export a copy to back it up. To move data between the Mac app and the browser, use the same file: the Mac app keeps it at {path}. Import that file here, or export from here and put it in that folder while the Mac app is closed.'),
              'path',
              <code style={{ overflowWrap: 'anywhere' }}>~/Library/Application Support/Fintrack/fintrack.json</code>,
            )}
          after={
            <>
              {importError && (
                <div className="banner" role="alert">
                  <Icon name="alert-circle" size={16} />
                  <span className="grow">{importError}</span>
                  <Button variant="ghost" size="sm" iconOnly icon="x" onClick={() => setImportError(null)}>{t('Dismiss')}</Button>
                </div>
              )}
              {notice && (
                <div className="banner banner-neutral" role="status">
                  <Icon name="check" size={16} />
                  <span className="grow">{notice}</span>
                  <Button variant="ghost" size="sm" iconOnly icon="x" onClick={() => setNotice(null)}>{t('Dismiss')}</Button>
                </div>
              )}
            </>
          }>
          <ActionRow icon="file-spreadsheet" title={t('Export to Excel')} onClick={exportExcel}
            detail={t('Transactions, accounts, budgets and goals as a spreadsheet. Opens in Excel, Numbers and Google Sheets.')} />
          {inTelegram
            ? <ActionRow icon="copy" title={t('Copy JSON')} onClick={copyJSON} detail={t('Copies everything as the text of a fintrack.json file.')} />
            : <ActionRow icon="download" title={t('Export JSON')} onClick={exportJSON} detail={t('Saves everything to a fintrack.json file.')} />}
          <ActionRow icon="upload" title={t('Import JSON')} onClick={() => fileInput.current?.click()} detail={t('Replaces your data with a fintrack.json file.')} />
        </Group>
        <input ref={fileInput} type="file" accept="application/json,.json" hidden onChange={onFile} />

        {/* Rarely needed and hard to undo, so it sits last and closed. */}
        <Card className="settings-list">
          <details className="settings-details">
            <summary className="settings-row">
              <RowIcon name="rotate-ccw" />
              <span className="settings-text"><span className="settings-title">{t('Reset data')}</span></span>
              <Icon name="chevron-right" size={18} strokeWidth={2} className="settings-chevron" />
            </summary>
            <ActionRow icon="layout-grid" title={t('Load sample data')} onClick={() => setConfirmingSample(true)}
              detail={t('Replaces your transactions, budgets, goals and accounts with a demo dataset.')} />
            <ActionRow icon="trash" danger title={t('Erase all data')} onClick={() => setConfirmingErase(true)}
              detail={t('Removes every transaction, budget, goal and account. This cannot be undone.')} />
          </details>
        </Card>

        <footer className="settings-about">
          <BrandMark size={40} />
          <span className="semibold">Fintrack 1.1</span>
          <span className="settings-detail">{inTelegram ? t('Personal finance, in Telegram') : t('Personal finance, in your browser')}</span>
          <span className="settings-detail">{t('The web version of Fintrack for macOS.')}</span>
        </footer>
      </div>

      <ConfirmDialog
        open={confirmingSample}
        title={t('Load sample data?')}
        message={t('Your transactions, budgets, goals and accounts will be replaced with a demo dataset. Your display currency and exchange rates are kept.')}
        confirmTitle={t('Load sample data')}
        destructive={false}
        onConfirm={resetToSampleData}
        onClose={() => setConfirmingSample(false)}
      />
      <ConfirmDialog
        open={confirmingErase}
        title={t('Erase all data?')}
        message={t('Every transaction, budget, goal and account will be permanently deleted. This cannot be undone.')}
        confirmTitle={t('Erase everything')}
        onConfirm={eraseAll}
        onClose={() => setConfirmingErase(false)}
      />
      <ConfirmDialog
        open={confirmingUpload}
        title={t('Replace the cloud copy?')}
        message={t('What is on this device will be uploaded and will replace your data in Telegram on every other device.')}
        confirmTitle={t('Upload')}
        onConfirm={() => syncNow('push')}
        onClose={() => setConfirmingUpload(false)}
      />
      <ConfirmDialog
        open={pendingImport !== null}
        title={t('Replace your data with this file?')}
        message={inTelegram
          ? t('The file has {summary}. Everything here, including your display currency and exchange rates, will be replaced.', { summary: importSummary })
          : t('The file has {summary}. Everything in this browser, including your display currency and exchange rates, will be replaced.', { summary: importSummary })}
        confirmTitle={t('Replace data')}
        onConfirm={() => {
          if (!pendingImport) return
          replaceAll(pendingImport)
          setNotice(t('Imported {summary}.', { summary: importSummary }))
        }}
        onClose={() => setPendingImport(null)}
      />
    </Page>
  )
}

function syncLine(sync: SyncStatus): string {
  if (sync.phase === 'syncing') return t('Syncing…')
  if (sync.phase === 'error') return t('Couldn’t sync: {error}', { error: sync.error ?? t('unknown error') })
  if (sync.lastSyncedAt === null) return t('Not synced yet')
  return t('Synced at {time}', { time: new Date(sync.lastSyncedAt).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) })
}

/** One titled block of settings: a small heading, the rows in one card, and an optional note under it. */
function Group({ title, note, after, children }: { title: string; note?: ReactNode; after?: ReactNode; children: ReactNode }) {
  return (
    <section className="settings-group">
      <h2>{title}</h2>
      <Card className="settings-list">{children}</Card>
      {after}
      {note && <p className="settings-note">{note}</p>}
    </section>
  )
}

function RowIcon({ name }: { name: string }) {
  return <span className="settings-icon" aria-hidden="true"><Icon name={name} size={17} strokeWidth={2} /></span>
}

function RowHead({ icon, title }: { icon: string; title: string }) {
  return (
    <span className="settings-row-head" aria-hidden="true">
      <RowIcon name={icon} />
      <span className="settings-title">{title}</span>
    </span>
  )
}

/** A whole row that does something when tapped. */
function ActionRow({ icon, title, detail, danger, onClick }: { icon: string; title: string; detail?: string; danger?: boolean; onClick: () => void }) {
  return (
    <button type="button" className={`settings-row${danger ? ' is-danger' : ''}`} onClick={onClick}>
      <RowIcon name={icon} />
      <span className="settings-text">
        <span className="settings-title">{title}</span>
        {detail && <span className="settings-detail">{detail}</span>}
      </span>
    </button>
  )
}
