import { screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { renderAdmin, moderator } from '@admin/test/render'
import { installFakeSupabase } from '@admin/test/fakeSupabase'
import PaymentsPage from './PaymentsPage'
import { PAYMENTS_PAGE } from './api'
import type { PaymentItem, PaymentSettings, PaymentStats } from './types'

const SETTINGS: PaymentSettings = {
  enforce_payment: true,
  amount_halalas: 2300,
  currency: 'SAR',
  period_days: 30,
  updated_at: '2026-12-01T09:00:00+00:00',
}

const STATS: PaymentStats = {
  as_of: '2026-12-14T12:00:00+00:00',
  month_start: '2026-11-30T21:00:00+00:00',
  settings: SETTINGS,
  revenue: { month_halalas: 6900, month_count: 3, last_30d_halalas: 9200, total_halalas: 25300, total_count: 11 },
  monthly: [
    { month: '2026-07', amount_halalas: 0, count: 0 },
    { month: '2026-08', amount_halalas: 0, count: 0 },
    { month: '2026-09', amount_halalas: 2300, count: 1 },
    { month: '2026-10', amount_halalas: 6900, count: 3 },
    { month: '2026-11', amount_halalas: 9200, count: 4 },
    { month: '2026-12', amount_halalas: 6900, count: 3 },
  ],
  subscriptions: { active: 8, expiring_7d: 2, overdue_published: 0, auto_expired: 1 },
  published_without_subscription: 0,
  initiated_24h: 4,
}

function payment(over: Partial<PaymentItem>): PaymentItem {
  return {
    id: crypto.randomUUID(),
    status: 'PAID',
    amount_halalas: 2300,
    currency: 'SAR',
    period_days: 30,
    created_at: '2026-12-10T09:00:00+00:00',
    paid_at: '2026-12-10T09:01:00+00:00',
    moyasar_invoice_id: 'inv_test_1',
    moyasar_payment_id: 'pay_test_1',
    listing_id: 'a1b2c3d4-0000-4000-8000-000000000001',
    public_ref: 'k7m2q9xa',
    listing_status: 'PUBLISHED',
    listing_deleted: false,
    title: 'ناقة مجاهيم للبيع',
    owner_id: 'a1b2c3d4-0000-4000-8000-0000000000aa',
    owner_display_name: 'معلن تجريبي',
    ...over,
  }
}

/** خادم مزيف بسلوك العقد: يحفظ الإعدادات ويتحقق من حدودها، ويصفي الدفعات بالحالة. */
function setup(opts: { payments?: PaymentItem[]; stats?: PaymentStats } = {}) {
  let settings = { ...SETTINGS }
  const all = opts.payments ?? [payment({})]
  const fake = installFakeSupabase({
    rpc: {
      admin_get_payment_settings: () => settings,
      admin_update_payment_settings: ({ p_enforce_payment, p_amount_halalas, p_period_days }) => {
        const fields: string[] = []
        if ((p_amount_halalas as number) < 100 || (p_amount_halalas as number) > 1_000_000) fields.push('p_amount_halalas')
        if ((p_period_days as number) < 1 || (p_period_days as number) > 366) fields.push('p_period_days')
        if (fields.length) throw { code: 'VALIDATION_FAILED', details: { fields } }
        settings = {
          ...settings,
          enforce_payment: p_enforce_payment as boolean,
          amount_halalas: p_amount_halalas as number,
          period_days: p_period_days as number,
          updated_at: new Date().toISOString(),
        }
        return settings
      },
      admin_payment_stats: () => ({ ...(opts.stats ?? STATS), settings }),
      admin_list_payments: ({ p_status, p_limit }) => all.filter((p) => !p_status || p.status === p_status).slice(0, p_limit as number),
    },
  })
  return fake
}

const ROUTE = { route: '/admin/payments', path: '/admin/payments' }

describe('PaymentsPage', () => {
  it('shows settings, revenue tiles, the monthly table and the payments list', async () => {
    const fake = setup({
      payments: [
        payment({ title: 'ناقة مجاهيم للبيع' }),
        payment({ status: 'INITIATED', paid_at: null, moyasar_payment_id: null, title: 'قعود وضح', listing_status: 'DRAFT' }),
      ],
    })
    renderAdmin(<PaymentsPage />, ROUTE)

    const settingsCard = (await screen.findByRole('heading', { name: 'إعدادات الدفع' })).closest('section')!
    expect(await within(settingsCard).findByText('23 ر.س')).toBeInTheDocument()
    expect(within(settingsCard).getByText('30 يومًا')).toBeInTheDocument()
    expect(within(settingsCard).getByText('مفعل')).toBeInTheDocument()

    expect(await screen.findByTestId('revenue-month')).toHaveTextContent('69 ر.س')
    expect(screen.getByTestId('revenue-30d')).toHaveTextContent('92 ر.س')
    expect(screen.getByTestId('revenue-total')).toHaveTextContent('253 ر.س')
    expect(screen.getByTestId('subs-active')).toHaveTextContent('8')
    expect(screen.getByTestId('subs-expired')).toHaveTextContent('1')
    expect(screen.getByTestId('initiated-24h')).toHaveTextContent('4')
    expect(screen.getByText(/قبل رسوم بوابة الدفع/)).toBeInTheDocument()

    // الشهري: الأحدث أولًا.
    const monthly = screen.getByRole('table', { name: /الإيراد الشهري/ })
    const firstRow = within(monthly).getAllByRole('row')[1]!
    expect(firstRow).toHaveTextContent('69 ر.س')
    expect(firstRow).toHaveTextContent('2026')

    const list = await screen.findByRole('table', { name: 'دفعات الاشتراك' })
    expect(within(list).getByRole('link', { name: 'ناقة مجاهيم للبيع' })).toHaveAttribute('href', '/admin/listings/a1b2c3d4-0000-4000-8000-000000000001')
    expect(within(list).getByText('لم تكتمل')).toBeInTheDocument()
    expect(within(list).getByText('pay_test_1')).toBeInTheDocument()
    expect(within(list).getByText('inv_test_1')).toBeInTheDocument()
    expect(fake.rpcCalls('admin_list_payments')[0]).toEqual({ p_limit: PAYMENTS_PAGE })
    // لا رابط دفع ولا بيانات بطاقة في الواجهة.
    expect(screen.queryByText(/checkout|بطاقة رقم/i)).not.toBeInTheDocument()
  })

  it('filters by status and search through the URL and rpc args', async () => {
    const fake = setup({ payments: [payment({ title: 'مدفوعة 1' }), payment({ status: 'INITIATED', paid_at: null, title: 'معلقة 1' })] })
    renderAdmin(<PaymentsPage />, ROUTE)
    const list = await screen.findByRole('table', { name: 'دفعات الاشتراك' })
    expect(within(list).getByText('معلقة 1')).toBeInTheDocument()

    await userEvent.selectOptions(screen.getByLabelText('الحالة'), 'PAID')
    await waitFor(() => expect(fake.rpcCalls('admin_list_payments').at(-1)).toEqual({ p_status: 'PAID', p_limit: PAYMENTS_PAGE }))
    await waitFor(() => expect(screen.queryByText('معلقة 1')).not.toBeInTheDocument())

    await userEvent.type(screen.getByLabelText('بحث'), '  K7M2Q9XA ')
    await userEvent.click(screen.getByRole('button', { name: 'بحث' }))
    await waitFor(() =>
      expect(fake.rpcCalls('admin_list_payments').at(-1)).toEqual({ p_status: 'PAID', p_query: 'K7M2Q9XA', p_limit: PAYMENTS_PAGE }),
    )

    await userEvent.click(screen.getByRole('button', { name: 'مسح التصفية' }))
    await waitFor(() => expect(fake.rpcCalls('admin_list_payments').at(-1)).toEqual({ p_limit: PAYMENTS_PAGE }))
  })

  it('pages with the cursor of the last item', async () => {
    const page = Array.from({ length: PAYMENTS_PAGE }, (_, i) =>
      payment({ title: `دفعة ${i}`, created_at: new Date(Date.UTC(2026, 11, 10, 9, 0, 0) - i * 60_000).toISOString() }),
    )
    const fake = setup({ payments: page })
    renderAdmin(<PaymentsPage />, ROUTE)
    await screen.findByRole('table', { name: 'دفعات الاشتراك' })
    await userEvent.click(await screen.findByRole('button', { name: /تحميل المزيد/ }))
    const last = page[PAYMENTS_PAGE - 1]!
    await waitFor(() =>
      expect(fake.rpcCalls('admin_list_payments').at(-1)).toEqual({
        p_limit: PAYMENTS_PAGE,
        p_after_created_at: last.created_at,
        p_after_id: last.id,
      }),
    )
  })

  it('edits settings after confirming the listed changes, with an optional note', async () => {
    const fake = setup()
    renderAdmin(<PaymentsPage />, ROUTE)
    const amount = await screen.findByLabelText('مبلغ الاشتراك (ريال)')
    const save = screen.getByRole('button', { name: 'حفظ الإعدادات…' })
    expect(save).toBeDisabled()

    await userEvent.clear(amount)
    await userEvent.type(amount, '25.5')
    await userEvent.clear(screen.getByLabelText('مدة الاشتراك (يوم)'))
    await userEvent.type(screen.getByLabelText('مدة الاشتراك (يوم)'), '60')
    await userEvent.click(save)

    const dialog = await screen.findByRole('dialog')
    expect(within(dialog).getByText('المبلغ من 23 ر.س إلى 25.50 ر.س.')).toBeInTheDocument()
    expect(within(dialog).getByText('المدة من 30 يومًا إلى 60 يومًا.')).toBeInTheDocument()
    await userEvent.type(within(dialog).getByLabelText(/سبب التعديل/), 'تعديل السعر')
    await userEvent.click(within(dialog).getByRole('button', { name: 'تأكيد التعديل' }))

    await waitFor(() =>
      expect(fake.rpcCalls('admin_update_payment_settings')).toEqual([
        { p_enforce_payment: true, p_amount_halalas: 2550, p_period_days: 60, p_note: 'تعديل السعر' },
      ]),
    )
    expect(await screen.findByText('حُفظت إعدادات الدفع.')).toBeInTheDocument()
    const settingsCard = screen.getByRole('heading', { name: 'إعدادات الدفع' }).closest('section')!
    expect(await within(settingsCard).findByText('25.50 ر.س')).toBeInTheDocument()
  })

  it('turning enforcement off warns in the dialog and sends no note when left empty', async () => {
    const fake = setup()
    renderAdmin(<PaymentsPage />, ROUTE)
    await userEvent.click(await screen.findByLabelText('إلزام الدفع قبل نشر الإعلانات الجديدة'))
    await userEvent.click(screen.getByRole('button', { name: 'حفظ الإعدادات…' }))
    const dialog = await screen.findByRole('dialog')
    expect(within(dialog).getByText('إيقاف إلزام الدفع قبل النشر.')).toBeInTheDocument()
    expect(within(dialog).getByText(/دون دفع/)).toBeInTheDocument()
    await userEvent.click(within(dialog).getByRole('button', { name: 'تأكيد التعديل' }))
    await waitFor(() =>
      expect(fake.rpcCalls('admin_update_payment_settings')).toEqual([{ p_enforce_payment: false, p_amount_halalas: 2300, p_period_days: 30 }]),
    )
  })

  it('validates amount and period locally before any call', async () => {
    const fake = setup()
    renderAdmin(<PaymentsPage />, ROUTE)
    const amount = await screen.findByLabelText('مبلغ الاشتراك (ريال)')
    await userEvent.clear(amount)
    await userEvent.type(amount, '0.5')
    await userEvent.clear(screen.getByLabelText('مدة الاشتراك (يوم)'))
    await userEvent.type(screen.getByLabelText('مدة الاشتراك (يوم)'), '400')
    await userEvent.click(screen.getByRole('button', { name: 'حفظ الإعدادات…' }))
    expect(await screen.findByText(/المبلغ من 1 إلى 10,000 ريال/)).toBeInTheDocument()
    expect(screen.getByText('أدخل عدد أيام صحيحًا من 1 إلى 366.')).toBeInTheDocument()
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument()
    expect(fake.rpcCalls('admin_update_payment_settings')).toEqual([])
  })

  it('warns about overdue and never-paid published listings when enforced', async () => {
    setup({ stats: { ...STATS, subscriptions: { ...STATS.subscriptions, overdue_published: 3 }, published_without_subscription: 5 } })
    renderAdmin(<PaymentsPage />, ROUTE)
    expect(await screen.findByText('إعلانات منشورة انتهى اشتراكها')).toBeInTheDocument()
    expect(screen.getByText(/expire_unpaid_listings/)).toBeInTheDocument()
    expect(screen.getByText('منشور قبل تفعيل الدفع')).toBeInTheDocument()
  })

  it('a moderator with payments.read only sees data but cannot edit', async () => {
    const fake = setup()
    renderAdmin(<PaymentsPage />, { ...ROUTE, whoami: moderator(['payments.read']) })
    expect(await screen.findByTestId('revenue-month')).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'حفظ الإعدادات…' })).not.toBeInTheDocument()
    expect(screen.getByText(/التعديل لمن يملك صلاحية/)).toBeInTheDocument()
    // بلا listings.review/hide ولا accounts.manage: نصوص بلا روابط.
    const list = await screen.findByRole('table', { name: 'دفعات الاشتراك' })
    expect(within(list).queryByRole('link')).not.toBeInTheDocument()
    expect(within(list).getByText('ناقة مجاهيم للبيع')).toBeInTheDocument()
    expect(fake.rpcCalls('admin_update_payment_settings')).toEqual([])
  })

  it('settings.manage without payments.read edits settings but never asks for stats or payments', async () => {
    const fake = setup()
    renderAdmin(<PaymentsPage />, { ...ROUTE, whoami: moderator(['settings.manage']) })
    expect(await screen.findByRole('button', { name: 'حفظ الإعدادات…' })).toBeInTheDocument()
    expect(screen.getByText(/متاحان لمن يملك صلاحية/)).toBeInTheDocument()
    expect(fake.rpcCalls('admin_payment_stats')).toEqual([])
    expect(fake.rpcCalls('admin_list_payments')).toEqual([])
  })

  it('shows an error state when settings fail to load', async () => {
    const fake = setup()
    fake.failRpc('admin_get_payment_settings', 'FORBIDDEN', {}, 1)
    renderAdmin(<PaymentsPage />, ROUTE)
    expect(await screen.findByText('تعذر تحميل إعدادات الدفع')).toBeInTheDocument()
  })
})
