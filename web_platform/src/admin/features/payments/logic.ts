import type { Tone } from '@admin/ui'
import type { PaymentSettings, PaymentStatus } from './types'

/** حدود الخادم في admin_update_payment_settings (القيد في payment_settings). */
export const AMOUNT_MIN_HALALAS = 100
export const AMOUNT_MAX_HALALAS = 1_000_000
export const PERIOD_MIN_DAYS = 1
export const PERIOD_MAX_DAYS = 366
export const NOTE_MAX = 500

export const PAYMENT_STATUS_LABELS: Record<PaymentStatus, string> = {
  PAID: 'مدفوعة',
  INITIATED: 'لم تكتمل',
}

export const PAYMENT_STATUS_TONES: Record<PaymentStatus, Tone> = {
  PAID: 'success',
  INITIATED: 'neutral',
}

const sarInt = new Intl.NumberFormat('en-US', { maximumFractionDigits: 0 })
const sarFrac = new Intl.NumberFormat('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })

/** المبلغ بالهللات نصًا بالريال: 2300 ← «23 ر.س»، و2350 ← «23.50 ر.س». */
export function formatSar(halalas: number | null | undefined): string {
  if (halalas === null || halalas === undefined) return '—'
  const fmt = halalas % 100 === 0 ? sarInt : sarFrac
  return `${fmt.format(halalas / 100)} ر.س`
}

/** قيمة حقل المبلغ بالريال من الهللات: 2300 ← «23»، و2350 ← «23.5». */
export function halalasToSarText(halalas: number): string {
  return String(halalas / 100)
}

function latinDigits(raw: string): string {
  return raw
    .replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x0660))
    .replace(/[۰-۹]/g, (d) => String(d.charCodeAt(0) - 0x06f0))
    .replace(/٫/g, '.')
    .replace(/[,،\s]/g, '')
}

export interface ParseResult {
  value?: number
  error?: string
}

/** مبلغ بالريال (حتى خانتين عشريتين) ← هللات داخل حدود الخادم. */
export function parseSarToHalalas(raw: string): ParseResult {
  const t = latinDigits(raw)
  if (t === '') return { error: 'أدخل مبلغ الاشتراك.' }
  if (!/^\d{1,5}(\.\d{1,2})?$/.test(t)) return { error: 'أدخل مبلغًا بالريال، وحتى خانتين بعد الفاصلة (مثل 23 أو 23.50).' }
  const halalas = Math.round(Number(t) * 100)
  if (halalas < AMOUNT_MIN_HALALAS || halalas > AMOUNT_MAX_HALALAS) {
    return { error: `المبلغ من ${AMOUNT_MIN_HALALAS / 100} إلى ${sarInt.format(AMOUNT_MAX_HALALAS / 100)} ريال.` }
  }
  return { value: halalas }
}

export function parsePeriodDays(raw: string): ParseResult {
  const t = latinDigits(raw)
  if (!/^\d{1,3}$/.test(t)) return { error: `أدخل عدد أيام صحيحًا من ${PERIOD_MIN_DAYS} إلى ${PERIOD_MAX_DAYS}.` }
  const n = Number(t)
  if (n < PERIOD_MIN_DAYS || n > PERIOD_MAX_DAYS) return { error: `أدخل عدد أيام صحيحًا من ${PERIOD_MIN_DAYS} إلى ${PERIOD_MAX_DAYS}.` }
  return { value: n }
}

/** «30 يومًا»، «يوم واحد»، «يومان»، «3 أيام». */
export function formatDays(n: number): string {
  if (n === 1) return 'يوم واحد'
  if (n === 2) return 'يومان'
  if (n >= 3 && n <= 10) return `${n} أيام`
  return `${n} يومًا`
}

const monthFmt = new Intl.DateTimeFormat('ar-SA-u-nu-latn-ca-gregory', { month: 'long', year: 'numeric', timeZone: 'UTC' })

/** «2026-12» ← «ديسمبر 2026». */
export function monthLabel(month: string): string {
  const m = /^(\d{4})-(\d{2})$/.exec(month)
  if (!m) return month
  return monthFmt.format(new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, 15)))
}

/** وصف التغييرات لنافذة التأكيد، بالترتيب: الإنفاذ ثم المبلغ ثم المدة. */
export function describeChanges(before: PaymentSettings, next: { enforce_payment: boolean; amount_halalas: number; period_days: number }): string[] {
  const out: string[] = []
  if (before.enforce_payment !== next.enforce_payment) {
    out.push(next.enforce_payment ? 'تفعيل إلزام الدفع قبل النشر.' : 'إيقاف إلزام الدفع قبل النشر.')
  }
  if (before.amount_halalas !== next.amount_halalas) {
    out.push(`المبلغ من ${formatSar(before.amount_halalas)} إلى ${formatSar(next.amount_halalas)}.`)
  }
  if (before.period_days !== next.period_days) {
    out.push(`المدة من ${formatDays(before.period_days)} إلى ${formatDays(next.period_days)}.`)
  }
  return out
}
