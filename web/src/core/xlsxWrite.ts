/**
 * Minimal, dependency-free .xlsx writer: typed cells (text, number, day), a bold frozen header row with filters,
 * one or more sheets. Files are stored uncompressed, which every spreadsheet app reads. The Mac app's
 * XlsxWriter.swift writes the same structure.
 */

export type Cell = string | number | Date | null
export interface Sheet {
  name: string
  header: string[]
  rows: Cell[][]
  /** Column widths in characters. */
  widths: number[]
}

const XML = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
const NS = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
const REL = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
const PKG = 'http://schemas.openxmlformats.org/package/2006'

/** Escapes text and drops characters XML 1.0 forbids (stray control codes would make Excel refuse the file). */
function esc(s: string): string {
  return s
    // eslint-disable-next-line no-control-regex
    .replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f￾￿]/g, '')
    .replace(/[\ud800-\udbff](?![\udc00-\udfff])|(?<![\ud800-\udbff])[\udc00-\udfff]/g, '')
    .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')
}

/** 0 → "A", 26 → "AA". */
function column(i: number): string {
  let s = ''
  for (let n = i + 1; n > 0; n = Math.floor((n - 1) / 26)) s = String.fromCharCode(65 + ((n - 1) % 26)) + s
  return s
}

/** Excel's day number for the local calendar day. */
export function excelDay(d: Date): number {
  return Math.round((Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) - Date.UTC(1899, 11, 30)) / 86_400_000)
}

// Cell styles, by index in styles.xml: 1 header, 2 day, 3 whole number, 4 number with cents.
function cellXml(value: Cell, ref: string, header: boolean): string {
  if (value === null || value === '') return ''
  if (typeof value === 'string') {
    // Inline strings are always text, so a note like "=1+1" never runs as a formula.
    return `<c r="${ref}"${header ? ' s="1"' : ''} t="inlineStr"><is><t xml:space="preserve">${esc(value)}</t></is></c>`
  }
  if (value instanceof Date) return Number.isNaN(value.getTime()) ? '' : `<c r="${ref}" s="2"><v>${excelDay(value)}</v></c>`
  if (!Number.isFinite(value)) return ''
  return `<c r="${ref}" s="${Number.isInteger(value) ? 3 : 4}"><v>${value}</v></c>`
}

function sheetXml(s: Sheet): string {
  const rows = [s.header as Cell[], ...s.rows].map((cells, r) =>
    `<row r="${r + 1}">${cells.map((c, i) => cellXml(c, `${column(i)}${r + 1}`, r === 0)).join('')}</row>`)
  const cols = s.widths.map((w, i) => `<col min="${i + 1}" max="${i + 1}" width="${w}" customWidth="1"/>`).join('')
  return `${XML}<worksheet xmlns="${NS}"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>`
    + `<cols>${cols}</cols><sheetData>${rows.join('')}</sheetData>`
    + `<autoFilter ref="A1:${column(s.header.length - 1)}${s.rows.length + 1}"/></worksheet>`
}

/** Sheet names: at most 31 characters, none of \ / ? * [ ] : */
function sheetName(name: string): string {
  return esc(name.replace(/[\\/?*[\]:]/g, ' ').slice(0, 31))
}

const STYLES = `${XML}<styleSheet xmlns="${NS}">`
  + '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
  + '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
  + '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
  + '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
  + '<cellXfs count="5"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
  + '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
  // 14 = the reader's own short date; 3 = #,##0; 4 = #,##0.00 (separators follow their locale too).
  + [14, 3, 4].map((f) => `<xf numFmtId="${f}" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>`).join('')
  + '</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>'

const CRC_TABLE = Uint32Array.from({ length: 256 }, (_, n) => {
  let c = n
  for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1
  return c >>> 0
})

export function crc32(bytes: Uint8Array): number {
  let c = 0xffffffff
  for (const b of bytes) c = CRC_TABLE[(c ^ b) & 0xff] ^ (c >>> 8)
  return (c ^ 0xffffffff) >>> 0
}

function zip(files: [name: string, text: string][]): Uint8Array<ArrayBuffer> {
  const enc = new TextEncoder()
  const entries = files.map(([name, text]) => {
    const body = enc.encode(text)
    return { name: enc.encode(name), body, crc: crc32(body), offset: 0 }
  })
  const size = entries.reduce((n, e) => n + 30 + 46 + e.name.length * 2 + e.body.length, 22)
  const out = new Uint8Array(size)
  const view = new DataView(out.buffer)
  let p = 0
  const u16 = (v: number) => { view.setUint16(p, v, true); p += 2 }
  const u32 = (v: number) => { view.setUint32(p, v, true); p += 4 }
  const raw = (b: Uint8Array) => { out.set(b, p); p += b.length }
  // Version 2.0, UTF-8 names, stored, 1 Jan 1980, then CRC and sizes: shared by both headers.
  const common = (e: (typeof entries)[number]) => {
    u16(20); u16(0x0800); u16(0); u16(0); u16(0x21); u32(e.crc); u32(e.body.length); u32(e.body.length); u16(e.name.length); u16(0)
  }
  for (const e of entries) {
    e.offset = p
    u32(0x04034b50); common(e); raw(e.name); raw(e.body)
  }
  const directory = p
  for (const e of entries) {
    u32(0x02014b50); u16(20); common(e); u16(0); u16(0); u16(0); u32(0); u32(e.offset); raw(e.name)
  }
  const directorySize = p - directory
  u32(0x06054b50); u16(0); u16(0); u16(entries.length); u16(entries.length); u32(directorySize); u32(directory); u16(0)
  return out
}

export function writeXlsx(sheets: Sheet[]): Uint8Array<ArrayBuffer> {
  const each = (f: (s: Sheet, n: number) => string) => sheets.map((s, i) => f(s, i + 1)).join('')
  return zip([
    ['[Content_Types].xml', `${XML}<Types xmlns="${PKG}/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>`
      + '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      + '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      + each((_, n) => `<Override PartName="/xl/worksheets/sheet${n}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`) + '</Types>'],
    ['_rels/.rels', `${XML}<Relationships xmlns="${PKG}/relationships"><Relationship Id="rId1" Type="${REL}/officeDocument" Target="xl/workbook.xml"/></Relationships>`],
    ['xl/workbook.xml', `${XML}<workbook xmlns="${NS}" xmlns:r="${REL}"><sheets>${each((s, n) => `<sheet name="${sheetName(s.name)}" sheetId="${n}" r:id="rId${n}"/>`)}</sheets></workbook>`],
    ['xl/_rels/workbook.xml.rels', `${XML}<Relationships xmlns="${PKG}/relationships">${each((_, n) => `<Relationship Id="rId${n}" Type="${REL}/worksheet" Target="worksheets/sheet${n}.xml"/>`)}<Relationship Id="rId${sheets.length + 1}" Type="${REL}/styles" Target="styles.xml"/></Relationships>`],
    ['xl/styles.xml', STYLES],
    ...sheets.map((s, i): [string, string] => [`xl/worksheets/sheet${i + 1}.xml`, sheetXml(s)]),
  ])
}
