// منطق قسم السياسات الخالص (بلا React): التسميات، أدوات المحرر، المقارنة، التوقيت، تحذيرات النشر.
import type { Tone as BadgeTone } from '@admin/ui'
import type { ContentProblem } from '../../../../landing/lib/policy-markdown.mjs'
import type { BusinessField, ConsentChannel, ConsentContext, PolicyKind, PolicyStatus, VersionStatus } from './types'

export const SITE_ORIGIN = 'https://nawaderalibil.com'

export const POLICY_STATUS_LABELS: Record<PolicyStatus, string> = {
  DRAFT: 'مسودة',
  PUBLISHED: 'منشورة',
  SCHEDULED: 'مجدولة للنشر',
  ARCHIVED: 'مؤرشفة',
}

export const POLICY_STATUS_TONES: Record<PolicyStatus, BadgeTone> = {
  DRAFT: 'neutral',
  PUBLISHED: 'success',
  SCHEDULED: 'info',
  ARCHIVED: 'warning',
}

export const VERSION_STATUS_LABELS: Record<VersionStatus, string> = {
  CURRENT: 'سارٍ',
  SUPERSEDED: 'سابق',
  SCHEDULED: 'مجدول',
  WITHDRAWN: 'مسحوب',
}

export const VERSION_STATUS_TONES: Record<VersionStatus, BadgeTone> = {
  CURRENT: 'success',
  SUPERSEDED: 'neutral',
  SCHEDULED: 'info',
  WITHDRAWN: 'danger',
}

export const KIND_LABELS: Record<PolicyKind, string> = {
  TERMS: 'الشروط والأحكام',
  PRIVACY: 'سياسة الخصوصية',
  PAYMENT_REFUND: 'سياسة الدفع والاسترداد',
  ADVERTISING: 'سياسة الإعلانات',
  COMPLAINTS: 'الشكاوى والدعم',
  ACCOUNT_DELETION: 'حذف الحساب والبيانات',
}

/** السياسات التي يوافق عليها المستخدم عند التسجيل (pending_policy_ids). */
export const ACCOUNT_CONSENT_KINDS: readonly PolicyKind[] = ['TERMS', 'PRIVACY']
/** السياسات التي يوافق عليها قبل الدفع (payment_policy_ids). */
export const PAYMENT_CONSENT_KINDS: readonly PolicyKind[] = ['TERMS', 'PAYMENT_REFUND']
/** لا تؤرشف (قيد policies_required_not_archived). */
export const REQUIRED_KINDS: readonly PolicyKind[] = ['TERMS', 'PRIVACY', 'PAYMENT_REFUND']

export const CONTEXT_LABELS: Record<ConsentContext, string> = {
  ACCOUNT: 'الحساب (التسجيل أو التحديث)',
  PAYMENT: 'قبل الدفع',
}

export const CHANNEL_LABELS: Record<ConsentChannel, string> = {
  WEB: 'الموقع',
  ANDROID: 'أندرويد',
  IOS: 'آيفون',
}

export const PROBLEM_LABELS: Record<ContentProblem, string> = {
  too_short: 'النص أقصر من الحد الأدنى (20 حرفًا).',
  too_long: 'النص أطول من الحد الأقصى (100,000 حرف).',
  control_chars: 'في النص محارف تحكم غير مرئية؛ أعد لصقه نصًا عاديًا.',
  html_not_allowed: 'وسوم HTML غير مسموحة؛ استخدم أدوات التنسيق.',
  bad_link: 'رابط بهدف غير مسموح؛ المسموح: https:// أو mailto: أو tel: أو مسار داخلي يبدأ بـ/.',
  placeholders: 'في النص علامات [[...]] لم تستكمل؛ لا ينشر قبل استكمالها.',
}

export function problemLabel(code: string): string {
  return (PROBLEM_LABELS as Record<string, string>)[code] ?? code
}

export const BUSINESS_FIELD_LABELS: Record<BusinessField, string> = {
  platform_name: 'اسم المنصة',
  legal_name: 'الاسم القانوني للمنشأة',
  trade_name: 'الاسم التجاري',
  cr_number: 'رقم السجل التجاري',
  unified_number: 'الرقم الوطني الموحد',
  vat_number: 'الرقم الضريبي',
  national_address: 'العنوان الوطني',
  email: 'البريد الإلكتروني',
  phone: 'رقم خدمة العملاء',
  whatsapp: 'واتساب',
  working_hours: 'ساعات العمل',
  website: 'الموقع الإلكتروني',
}

export const BUSINESS_FIELD_HINTS: Partial<Record<BusinessField, string>> = {
  cr_number: '10 أرقام.',
  unified_number: '10 أرقام تبدأ بـ7.',
  vat_number: '15 رقمًا تبدأ وتنتهي بـ3. اتركه فارغًا إن لم تكن المنشأة مسجلة في ضريبة القيمة المضافة.',
  phone: 'أرقام فقط، ويجوز أن تبدأ بـ+.',
  whatsapp: 'بالصيغة +9665XXXXXXXX.',
  website: 'يبدأ بـhttps://',
}

/** تحقق محلي يطابق قيود business_profile؛ الخادم يفحص مجددًا. */
export function validateBusinessField(field: BusinessField, raw: string): string | null {
  const v = raw.trim().replace(/\s+/g, ' ')
  if (field === 'platform_name') return v.length < 2 || v.length > 80 ? 'من 2 إلى 80 حرفًا.' : null
  if (!v) return null
  const digits = v.replace(/ /g, '').replace(/[٠-٩]/g, (d) => String('٠١٢٣٤٥٦٧٨٩'.indexOf(d)))
  switch (field) {
    case 'legal_name':
    case 'trade_name':
      return v.length < 2 || v.length > 200 ? 'من 2 إلى 200 حرف.' : null
    case 'cr_number':
      return /^[0-9]{10}$/.test(digits) ? null : 'رقم السجل 10 أرقام.'
    case 'unified_number':
      return /^7[0-9]{9}$/.test(digits) ? null : 'الرقم الموحد 10 أرقام تبدأ بـ7.'
    case 'vat_number':
      return /^3[0-9]{13}3$/.test(digits) ? null : 'الرقم الضريبي 15 رقمًا يبدأ وينتهي بـ3.'
    case 'national_address':
      return v.length < 5 || v.length > 300 ? 'من 5 إلى 300 حرف.' : null
    case 'email':
      return /^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$/i.test(v) ? null : 'بريد غير صالح.'
    case 'phone':
      return /^\+?[0-9]{7,15}$/.test(digits) ? null : 'رقم غير صالح.'
    case 'whatsapp':
      return /^\+9665[0-9]{8}$/.test(digits) ? null : 'بالصيغة +9665XXXXXXXX.'
    case 'working_hours':
      return v.length < 3 || v.length > 200 ? 'من 3 إلى 200 حرف.' : null
    case 'website':
      return /^https:\/\/[a-z0-9.-]+\.[a-z]{2,}(\/.*)?$/.test(v) ? null : 'رابط يبدأ بـhttps://'
    default:
      return null
  }
}

// ---------------------------------------------------------------------------
// أدوات المحرر: تعديل النص حول التحديد
// ---------------------------------------------------------------------------

export type ToolbarAction = 'h2' | 'h3' | 'bold' | 'ul' | 'ol' | 'link' | 'placeholder'

export interface EditState {
  value: string
  start: number
  end: number
}

/** نطاق الأسطر الكاملة التي يشملها التحديد. */
function lineRange(value: string, start: number, end: number): [number, number] {
  const from = value.lastIndexOf('\n', start - 1) + 1
  const nl = value.indexOf('\n', end > start && value[end - 1] === '\n' ? end - 1 : end)
  return [from, nl === -1 ? value.length : nl]
}

const PREFIX = /^(#{2,3} |- |\d{1,3}\. )/

function prefixLines(s: EditState, make: (i: number) => string): EditState {
  const [from, to] = lineRange(s.value, s.start, s.end)
  const lines = s.value.slice(from, to).split('\n')
  let n = 0
  const out = lines
    .map((line) => {
      const bare = line.replace(PREFIX, '')
      if (!bare.trim()) return bare
      return make(n++) + bare
    })
    .join('\n')
  const value = s.value.slice(0, from) + out + s.value.slice(to)
  return { value, start: from, end: from + out.length }
}

function wrap(s: EditState, before: string, after: string, fallback: string, selectInner?: [number, number]): EditState {
  const selected = s.value.slice(s.start, s.end)
  const inner = selected || fallback
  const value = s.value.slice(0, s.start) + before + inner + after + s.value.slice(s.end)
  if (selectInner) {
    const base = s.start + before.length + inner.length
    return { value, start: base + selectInner[0], end: base + selectInner[1] }
  }
  return { value, start: s.start + before.length, end: s.start + before.length + inner.length }
}

/** يطبق أداة على النص والتحديد ويعيد النص الجديد والتحديد بعده. */
export function applyToolbar(action: ToolbarAction, s: EditState): EditState {
  switch (action) {
    case 'h2':
      return prefixLines(s, () => '## ')
    case 'h3':
      return prefixLines(s, () => '### ')
    case 'ul':
      return prefixLines(s, () => '- ')
    case 'ol':
      return prefixLines(s, (i) => `${i + 1}. `)
    case 'bold':
      return wrap(s, '**', '**', 'نص عريض')
    case 'link': {
      // يحدد هدف الرابط بعد الإدراج ليكتبه المحرر مباشرة.
      const target = 'https://'
      return wrap(s, '[', `](${target})`, 'نص الرابط', [2, 2 + target.length])
    }
    case 'placeholder':
      return wrap(s, '[[يُستكمل: ', ']]', 'وصف ما يلزم استكماله')
  }
}

// ---------------------------------------------------------------------------
// المقارنة بين إصدارين (أسطر)
// ---------------------------------------------------------------------------

export type DiffOp = { type: 'same' | 'add' | 'del'; text: string }

/** فرق الأسطر بأطول تسلسل مشترك. نص ضخم جدًا يقارن كتلةً واحدة. */
export function diffLines(before: string, after: string): DiffOp[] {
  const a = before.replace(/\r\n?/g, '\n').split('\n')
  const b = after.replace(/\r\n?/g, '\n').split('\n')
  if (a.length * b.length > 4_000_000) {
    return [...a.map((text) => ({ type: 'del' as const, text })), ...b.map((text) => ({ type: 'add' as const, text }))]
  }
  const n = a.length
  const m = b.length
  const lcs: Uint32Array[] = Array.from({ length: n + 1 }, () => new Uint32Array(m + 1))
  for (let i = n - 1; i >= 0; i--) {
    const row = lcs[i]!
    const next = lcs[i + 1]!
    for (let j = m - 1; j >= 0; j--) {
      row[j] = a[i] === b[j] ? next[j + 1]! + 1 : Math.max(next[j]!, row[j + 1]!)
    }
  }
  const out: DiffOp[] = []
  let i = 0
  let j = 0
  while (i < n && j < m) {
    if (a[i] === b[j]) {
      out.push({ type: 'same', text: a[i]! })
      i++
      j++
    } else if (lcs[i + 1]![j]! >= lcs[i]![j + 1]!) {
      out.push({ type: 'del', text: a[i++]! })
    } else {
      out.push({ type: 'add', text: b[j++]! })
    }
  }
  while (i < n) out.push({ type: 'del', text: a[i++]! })
  while (j < m) out.push({ type: 'add', text: b[j++]! })
  return out
}

export function diffStats(ops: DiffOp[]): { added: number; removed: number } {
  let added = 0
  let removed = 0
  for (const op of ops) {
    if (op.type === 'add' && op.text.trim()) added++
    if (op.type === 'del' && op.text.trim()) removed++
  }
  return { added, removed }
}

// ---------------------------------------------------------------------------
// التوقيت: حقل datetime-local بتوقيت الرياض (UTC+3 دون توقيت صيفي)
// ---------------------------------------------------------------------------

const RIYADH_OFFSET_MS = 3 * 60 * 60 * 1000

/** قيمة حقل datetime-local (YYYY-MM-DDTHH:mm) بتوقيت الرياض. */
export function toRiyadhLocalInput(date: Date): string {
  return new Date(date.getTime() + RIYADH_OFFSET_MS).toISOString().slice(0, 16)
}

/** يحول قيمة الحقل (بتوقيت الرياض) إلى ISO UTC، أو null إن كانت غير صالحة. */
export function riyadhLocalInputToIso(value: string): string | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})$/.exec(value)
  if (!m) return null
  const [, y, mo, d, h, mi] = m.map(Number) as [number, number, number, number, number, number]
  const t = Date.UTC(y, mo - 1, d, h, mi) - RIYADH_OFFSET_MS
  return Number.isNaN(t) ? null : new Date(t).toISOString()
}

// ---------------------------------------------------------------------------
// الاعتماد والنشر
// ---------------------------------------------------------------------------

export const MATERIAL_NOTICE_DAYS = 7
const DAY_MS = 24 * 60 * 60 * 1000

export interface PublishCheckInput {
  kind: PolicyKind
  /** هل للسياسة إصدار سابق غير مسحوب؟ (ملخص التعديلات إلزامي حينها). */
  hasPrevious: boolean
  /** هل الإصدار الساري نص مؤقت؟ (أول نص حقيقي يطلب الموافقة دائمًا). */
  currentIsPlaceholder: boolean
  requiresReconsent: boolean
  changeSummary: string
  content: string
  title: string
  /** null = فوري. */
  effectiveAt: string | null
  now: Date
  /** قيمة حقل التاريخ كما أدخلت (للتحقق من صلاحيتها). */
  scheduleRequested: boolean
  hasScheduled: boolean
  contentProblems: string[]
}

export interface PublishCheck {
  blockers: string[]
  warnings: string[]
  /** هل سيطلب من المستخدمين الموافقة مجددًا؟ */
  willRequireReconsent: boolean
}

/** موانع النشر (يرفضها الخادم أيضًا) وتحذيراته (قرار الناشر). */
export function checkPublish(p: PublishCheckInput): PublishCheck {
  const blockers: string[] = []
  const warnings: string[] = []
  if (p.hasScheduled) blockers.push('يوجد إصدار مجدول لهذه السياسة؛ ألغِ جدولته أولًا.')
  for (const code of p.contentProblems) blockers.push(problemLabel(code))
  if (/\[\[/.test(p.title)) blockers.push('في العنوان علامة [[...]] لم تستكمل.')
  if (p.hasPrevious && !p.changeSummary.trim()) blockers.push('ملخص التعديلات إلزامي عند نشر إصدار جديد.')
  if (p.scheduleRequested) {
    if (!p.effectiveAt) blockers.push('تاريخ السريان غير صالح.')
    else {
      const at = new Date(p.effectiveAt).getTime()
      if (at <= p.now.getTime()) blockers.push('تاريخ السريان المجدول مضى؛ اختر وقتًا لاحقًا أو انشر فورًا.')
      if (at > p.now.getTime() + 365 * DAY_MS) blockers.push('لا تجدول أبعد من سنة.')
    }
  }

  const willRequireReconsent = p.requiresReconsent || !p.hasPrevious || p.currentIsPlaceholder
  const accountKind = ACCOUNT_CONSENT_KINDS.includes(p.kind)
  const paymentKind = PAYMENT_CONSENT_KINDS.includes(p.kind)
  if (willRequireReconsent && accountKind && p.hasPrevious) {
    const lead = p.effectiveAt ? new Date(p.effectiveAt).getTime() - p.now.getTime() : 0
    if (lead < MATERIAL_NOTICE_DAYS * DAY_MS) {
      warnings.push(
        `التعديل الجوهري يلزم إشعار المستخدمين المسجلين قبل سريانه بـ${MATERIAL_NOTICE_DAYS} أيام على الأقل (اللائحة التنفيذية لنظام التجارة الإلكترونية). اختر تاريخ سريان أبعد، أو انشر فورًا بعد مشورة قانونية.`,
      )
    }
  }
  if (willRequireReconsent && accountKind) {
    warnings.push('سيطلب التطبيق من كل مستخدم الموافقة على هذا الإصدار عند فتحه بعد سريانه.')
  }
  if (paymentKind) {
    warnings.push('كل دفعة بعد سريان هذا الإصدار تتطلب موافقة المعلن عليه قبل الدفع (حين يكون إلزام الموافقة مفعّلًا).')
  }
  return { blockers, warnings, willRequireReconsent }
}

/** المسار العام الكامل للسياسة. */
export function publicUrl(path: string): string {
  return SITE_ORIGIN + path
}
