import { policyProblems, renderPolicyHtml, toPlainText } from '../../../../landing/lib/policy-markdown.mjs'
import conformance from '@contracts/fixtures/policy-content.json'
import {
  applyToolbar,
  checkPublish,
  diffLines,
  diffStats,
  riyadhLocalInputToIso,
  toRiyadhLocalInput,
  validateBusinessField,
  type PublishCheckInput,
} from './logic'

describe('toolbar', () => {
  it('prefixes the selected lines with headings and lists, replacing an old prefix', () => {
    const value = 'سطر أول\n## سطر ثان\n\nسطر رابع'
    const all = { value, start: 0, end: value.length }
    expect(applyToolbar('ul', all).value).toBe('- سطر أول\n- سطر ثان\n\n- سطر رابع')
    expect(applyToolbar('ol', all).value).toBe('1. سطر أول\n2. سطر ثان\n\n3. سطر رابع')
    expect(applyToolbar('h3', { value, start: 2, end: 2 }).value).toBe('### سطر أول\n## سطر ثان\n\nسطر رابع')
  })

  it('wraps the selection in bold and inserts a link with its target selected', () => {
    const s = { value: 'نص مهم هنا', start: 3, end: 6 }
    expect(applyToolbar('bold', s).value).toBe('نص **مهم** هنا')
    const link = applyToolbar('link', { value: 'راسلنا', start: 0, end: 6 })
    expect(link.value).toBe('[راسلنا](https://)')
    expect(link.value.slice(link.start, link.end)).toBe('https://')
    const empty = applyToolbar('placeholder', { value: '', start: 0, end: 0 })
    expect(empty.value).toBe('[[يُستكمل: وصف ما يلزم استكماله]]')
    expect(policyProblems(empty.value.repeat(2), { publish: true })).toContain('placeholders')
  })
})

describe('diffLines', () => {
  it('marks added, removed and unchanged lines', () => {
    const ops = diffLines('أ\nب\nج', 'أ\nج\nد')
    expect(ops).toEqual([
      { type: 'same', text: 'أ' },
      { type: 'del', text: 'ب' },
      { type: 'same', text: 'ج' },
      { type: 'add', text: 'د' },
    ])
    expect(diffStats(ops)).toEqual({ added: 1, removed: 1 })
  })
})

describe('Riyadh datetime-local', () => {
  it('round-trips through UTC+3', () => {
    expect(riyadhLocalInputToIso('2026-12-24T09:30')).toBe('2026-12-24T06:30:00.000Z')
    expect(toRiyadhLocalInput(new Date('2026-12-24T06:30:00Z'))).toBe('2026-12-24T09:30')
    expect(riyadhLocalInputToIso('غير صالح')).toBeNull()
  })
})

describe('checkPublish', () => {
  const now = new Date('2026-12-16T09:00:00Z')
  const base: PublishCheckInput = {
    kind: 'TERMS',
    hasPrevious: true,
    currentIsPlaceholder: false,
    requiresReconsent: true,
    changeSummary: 'تعديل البند الخامس',
    content: '## عنوان\n\nنص كاف للنشر دون علامات.',
    title: 'الشروط والأحكام',
    effectiveAt: null,
    now,
    scheduleRequested: false,
    hasScheduled: false,
    contentProblems: [],
  }

  it('warns when a material change takes effect in less than 7 days, and not with enough notice', () => {
    const soon = checkPublish(base)
    expect(soon.blockers).toEqual([])
    expect(soon.warnings.some((w) => w.includes('7 أيام'))).toBe(true)
    expect(soon.willRequireReconsent).toBe(true)
    const later = checkPublish({ ...base, scheduleRequested: true, effectiveAt: new Date(now.getTime() + 8 * 86400000).toISOString() })
    expect(later.blockers).toEqual([])
    expect(later.warnings.some((w) => w.includes('7 أيام'))).toBe(false)
  })

  it('blocks placeholders, a missing change summary, a past schedule and an existing scheduled version', () => {
    const r = checkPublish({
      ...base,
      changeSummary: ' ',
      contentProblems: ['placeholders'],
      scheduleRequested: true,
      effectiveAt: '2026-12-15T09:00:00.000Z',
      hasScheduled: true,
    })
    expect(r.blockers).toHaveLength(4)
  })

  it('first real text after a placeholder always requires consent; payment policy warns about payment consent', () => {
    expect(checkPublish({ ...base, requiresReconsent: false, currentIsPlaceholder: true }).willRequireReconsent).toBe(true)
    const refund = checkPublish({ ...base, kind: 'PAYMENT_REFUND', requiresReconsent: false })
    expect(refund.willRequireReconsent).toBe(false)
    expect(refund.warnings.some((w) => w.includes('قبل الدفع'))).toBe(true)
  })
})

describe('business profile validation (mirrors business_profile checks)', () => {
  it('accepts valid values, empty optional fields and Arabic digits', () => {
    expect(validateBusinessField('cr_number', '١٠١٠١٢٣٤٥٦')).toBeNull()
    expect(validateBusinessField('vat_number', '300000000000003')).toBeNull()
    expect(validateBusinessField('legal_name', '')).toBeNull()
    expect(validateBusinessField('website', 'https://nawaderalibil.com')).toBeNull()
  })

  it('rejects malformed values', () => {
    expect(validateBusinessField('cr_number', '123')).not.toBeNull()
    expect(validateBusinessField('unified_number', '6000000000')).not.toBeNull()
    expect(validateBusinessField('whatsapp', '0500000000')).not.toBeNull()
    expect(validateBusinessField('platform_name', '')).not.toBeNull()
  })
})

interface ConformanceCase {
  name: string
  content: string
  problems?: string[]
  publish_problems?: string[]
  html?: string
  plain?: string
}

describe('shared renderer conformance (contracts/fixtures/policy-content.json)', () => {
  for (const c of (conformance as { cases: ConformanceCase[] }).cases) {
    it(c.name, () => {
      if (c.problems) expect(policyProblems(c.content)).toEqual(c.problems)
      if (c.publish_problems) expect(policyProblems(c.content, { publish: true })).toEqual(c.publish_problems)
      if (c.html !== undefined) expect(renderPolicyHtml(c.content).html).toBe(c.html)
      if (c.plain !== undefined) expect(toPlainText(c.content)).toBe(c.plain)
    })
  }
})
