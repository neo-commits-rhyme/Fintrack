/** Getting a generated file out of the page: a normal download, or the share sheet inside Telegram. */

export const XLSX_TYPE = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'

export function downloadFile(name: string, type: string, content: BlobPart) {
  const url = URL.createObjectURL(new Blob([content], { type }))
  const a = document.createElement('a')
  a.href = url
  a.download = name
  document.body.appendChild(a)
  a.click()
  a.remove()
  window.setTimeout(() => URL.revokeObjectURL(url), 1000)
}

/**
 * Offers the file through the system share sheet (save to Files, send to a chat…).
 * 'unavailable' means this browser can't share files, so the caller should use another way.
 */
export async function shareFile(name: string, type: string, content: BlobPart): Promise<'shared' | 'cancelled' | 'unavailable'> {
  const files = [new File([content], name, { type })]
  if (!navigator.canShare?.({ files })) return 'unavailable'
  try {
    await navigator.share({ files })
    return 'shared'
  } catch (err) {
    return err instanceof DOMException && err.name === 'AbortError' ? 'cancelled' : 'unavailable'
  }
}
