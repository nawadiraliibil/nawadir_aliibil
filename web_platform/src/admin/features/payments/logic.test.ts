import { describeChanges, formatDays, formatSar, halalasToSarText, monthLabel, parsePeriodDays, parseSarToHalalas } from './logic'
import type { PaymentSettings } from './types'

const SETTINGS: PaymentSettings = {
  enforce_payment: true,
  amount_halalas: 2300,
  currency: 'SAR',
  period_days: 30,
  updated_at: '2026-12-01T09:00:00Z',
}

describe('payments logic', () => {
  it('formats halalas as SAR without needless decimals', () => {
    expect(formatSar(2300)).toBe('23 ر.س')
    expect(formatSar(2350)).toBe('23.50 ر.س')
    expect(formatSar(1_000_000)).toBe('10,000 ر.س')
    expect(formatSar(0)).toBe('0 ر.س')
    expect(formatSar(null)).toBe('—')
    expect(halalasToSarText(2300)).toBe('23')
    expect(halalasToSarText(2350)).toBe('23.5')
  })

  it('parses SAR amounts into halalas within the server bounds', () => {
    expect(parseSarToHalalas('23')).toEqual({ value: 2300 })
    expect(parseSarToHalalas('23.5')).toEqual({ value: 2350 })
    expect(parseSarToHalalas('٢٣٫٥٠')).toEqual({ value: 2350 })
    expect(parseSarToHalalas('10,000')).toEqual({ value: 1_000_000 })
    expect(parseSarToHalalas('1')).toEqual({ value: 100 })
    expect(parseSarToHalalas('0.99').error).toMatch(/من 1 إلى 10,000/)
    expect(parseSarToHalalas('10000.01').error).toMatch(/من 1 إلى 10,000/)
    expect(parseSarToHalalas('23.555').error).toMatch(/خانتين/)
    expect(parseSarToHalalas('-5').error).toBeDefined()
    expect(parseSarToHalalas(' ').error).toBe('أدخل مبلغ الاشتراك.')
  })

  it('parses whole-day periods between 1 and 366', () => {
    expect(parsePeriodDays('30')).toEqual({ value: 30 })
    expect(parsePeriodDays('٣٦٦')).toEqual({ value: 366 })
    expect(parsePeriodDays('0').error).toBeDefined()
    expect(parsePeriodDays('367').error).toBeDefined()
    expect(parsePeriodDays('7.5').error).toBeDefined()
    expect(parsePeriodDays('').error).toBeDefined()
  })

  it('names day counts in Arabic', () => {
    expect(formatDays(1)).toBe('يوم واحد')
    expect(formatDays(2)).toBe('يومان')
    expect(formatDays(7)).toBe('7 أيام')
    expect(formatDays(30)).toBe('30 يومًا')
  })

  it('labels YYYY-MM months and passes through anything else', () => {
    expect(monthLabel('2026-12')).toMatch(/2026/)
    expect(monthLabel('2026-12')).not.toBe(monthLabel('2026-11'))
    expect(monthLabel('bad')).toBe('bad')
  })

  it('describes only what changed, enforcement first', () => {
    expect(describeChanges(SETTINGS, { enforce_payment: true, amount_halalas: 2300, period_days: 30 })).toEqual([])
    expect(describeChanges(SETTINGS, { enforce_payment: false, amount_halalas: 2500, period_days: 60 })).toEqual([
      'إيقاف إلزام الدفع قبل النشر.',
      'المبلغ من 23 ر.س إلى 25 ر.س.',
      'المدة من 30 يومًا إلى 60 يومًا.',
    ])
    expect(describeChanges({ ...SETTINGS, enforce_payment: false }, { enforce_payment: true, amount_halalas: 2300, period_days: 30 })).toEqual([
      'تفعيل إلزام الدفع قبل النشر.',
    ])
  })
})
