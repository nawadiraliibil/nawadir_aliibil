import { screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { renderAdmin, moderator } from '@admin/test/render'
import { installFakeSupabase } from '@admin/test/fakeSupabase'
import PoliciesPage from './PoliciesPage'
import PolicyEditorPage from './PolicyEditorPage'
import { CONSENTS_PAGE } from './api'
import type { BusinessProfile, ConsentRecord, ConsentStats, PolicyDetail, PolicyDraft, PolicyKind, PolicySummary, PolicyVersion } from './types'

const AT = '2026-12-10T09:00:00+00:00'
const VALID = '## الرسوم\n\nرسوم **نشر الإعلان** 23 ريالًا لمدة 30 يومًا، والتجديد يدوي.'

const NAMES: Record<PolicyKind, [string, string]> = {
  TERMS: ['terms', 'الشروط والأحكام'],
  PRIVACY: ['privacy', 'سياسة الخصوصية'],
  PAYMENT_REFUND: ['refund-policy', 'سياسة الدفع والاسترداد'],
  ADVERTISING: ['advertising-policy', 'سياسة نشر الإعلانات'],
  COMPLAINTS: ['contact', 'سياسة الشكاوى والتواصل'],
  ACCOUNT_DELETION: ['account-deletion', 'سياسة حذف الحساب والبيانات'],
}

function version(kind: PolicyKind, over: Partial<PolicyVersion> = {}): PolicyVersion {
  return {
    id: 1,
    kind,
    version: 1,
    title: `${NAMES[kind][1]} (نص مؤقت)`,
    summary: null,
    change_summary: null,
    requires_reconsent: false,
    is_placeholder: true,
    status: 'CURRENT',
    published_at: '2026-11-22T15:59:08+00:00',
    effective_at: '2026-11-22T15:59:08+00:00',
    published_by: null,
    published_by_email: null,
    restored_from_id: null,
    withdrawn_at: null,
    withdrawn_by: null,
    withdrawn_reason: null,
    content_length: 120,
    content: 'نص مؤقت لأغراض التطوير والاختبار فقط.',
    body: 'نص مؤقت لأغراض التطوير والاختبار فقط.',
    content_format: 'PLAIN',
    ...over,
  }
}

function draft(kind: PolicyKind, over: Partial<PolicyDraft> = {}): PolicyDraft {
  const content = over.content ?? VALID
  return {
    kind,
    title: NAMES[kind][1],
    summary: null,
    change_summary: null,
    requires_reconsent: false,
    based_on_id: null,
    restored_from_id: null,
    lock_version: 1,
    created_at: AT,
    created_by: null,
    updated_at: AT,
    updated_by: '22222222-2222-4222-8222-222222222222',
    updated_by_email: 'editor@example.test',
    content_length: content.length,
    unresolved_placeholders: content.includes('[['),
    content,
    ...over,
  }
}

function policy(kind: PolicyKind, over: Partial<PolicyDetail> = {}): PolicyDetail {
  const [slug, name] = NAMES[kind]
  const current = over.current ?? null
  return {
    kind,
    slug,
    name_ar: name,
    public_path: `/${slug}`,
    sort_order: 10,
    is_archived: false,
    archived_at: null,
    status: current ? 'PUBLISHED' : 'DRAFT',
    current,
    scheduled: null,
    draft: null,
    latest_version: current ? current.version : null,
    last_modified_at: AT,
    last_modified_by: null,
    last_modified_by_email: 'editor@example.test',
    ...over,
  }
}

const LIST: PolicySummary[] = [
  policy('TERMS', {
    current: version('TERMS'),
    draft: draft('TERMS', { content: '## الشروط\n\nنص الشروط [[يُستكمل: الاسم القانوني]] للمراجعة.' }),
  }),
  policy('PRIVACY', { current: version('PRIVACY', { id: 2, is_placeholder: false, title: 'سياسة الخصوصية', version: 3 }) }),
  policy('PAYMENT_REFUND', { draft: draft('PAYMENT_REFUND') }),
  policy('ADVERTISING', { draft: draft('ADVERTISING') }),
  policy('COMPLAINTS', { draft: draft('COMPLAINTS') }),
  policy('ACCOUNT_DELETION', { draft: draft('ACCOUNT_DELETION') }),
]

const editorRoute = (kind: PolicyKind) => ({ route: `/admin/policies/${kind}`, path: '/admin/policies/:kind' })

/** خادم مزيف بسلوك العقد: قفل المسودة، وVERSION_CHANGED، والنشر من المسودة المحفوظة. */
function setupEditor(initial: PolicyDetail, opts: { conflictWith?: string } = {}) {
  let state: PolicyDetail = initial
  const fake = installFakeSupabase({
    rpc: {
      admin_get_policy: () => state,
      admin_list_policy_versions: () => (state.current ? [state.current] : []),
      admin_save_policy_draft: (args) => {
        const lock = state.draft?.lock_version ?? null
        const expected = (args.p_expected_lock_version as number | undefined) ?? null
        if (opts.conflictWith || expected !== lock) {
          throw { code: 'VERSION_CHANGED', details: { current_lock_version: (lock ?? 0) + 1, updated_by_email: opts.conflictWith ?? null } }
        }
        const saved = draft(state.kind, {
          title: args.p_title as string,
          content: args.p_content as string,
          summary: (args.p_summary as string) || null,
          change_summary: (args.p_change_summary as string) || null,
          requires_reconsent: args.p_requires_reconsent as boolean,
          lock_version: (lock ?? 0) + 1,
        })
        state = { ...state, draft: saved }
        return saved
      },
      admin_publish_policy: (args) => {
        if (args.p_expected_lock_version !== state.draft?.lock_version) throw { code: 'VERSION_CHANGED', details: {} }
        const next = version(state.kind, {
          id: 50,
          version: (state.latest_version ?? 0) + 1,
          title: state.draft!.title,
          is_placeholder: false,
          content: state.draft!.content!,
          content_format: 'MARKDOWN',
          ...(args.p_effective_at ? { status: 'SCHEDULED' as const, effective_at: args.p_effective_at as string } : {}),
        })
        state = { ...state, draft: null, current: next, status: 'PUBLISHED', latest_version: next.version }
        return next
      },
    },
  })
  return fake
}

describe('PoliciesPage', () => {
  it('lists the six policies with status, version, dates and public links', async () => {
    installFakeSupabase({ rpc: { admin_list_policies: () => LIST } })
    renderAdmin(<PoliciesPage />, { route: '/admin/policies', path: '/admin/policies' })

    const table = await screen.findByRole('table', { name: 'السياسات القانونية والتجارية' })
    expect(within(table).getAllByRole('row')).toHaveLength(7)

    const terms = within(table).getByRole('link', { name: 'الشروط والأحكام' }).closest('tr')!
    expect(within(terms).getByText('منشورة')).toBeInTheDocument()
    expect(within(terms).getByText('نص مؤقت')).toBeInTheDocument()
    expect(within(terms).getByText('مسودة تعديل')).toBeInTheDocument()
    expect(within(terms).getByText('يحتاج استكمالًا')).toBeInTheDocument()
    expect(within(terms).getByRole('link', { name: '/terms' })).toHaveAttribute('href', 'https://nawaderalibil.com/terms')

    const privacy = within(table).getByRole('link', { name: 'سياسة الخصوصية' }).closest('tr')!
    expect(within(privacy).getByText('3')).toBeInTheDocument()
    expect(within(privacy).queryByText('نص مؤقت')).not.toBeInTheDocument()

    const refund = within(table).getByRole('link', { name: 'سياسة الدفع والاسترداد' }).closest('tr')!
    expect(within(refund).getByText('مسودة')).toBeInTheDocument()
    expect(within(refund).getByText('غير منشورة')).toBeInTheDocument()
    expect(within(refund).getByRole('link', { name: 'فتح' })).toHaveAttribute('href', '/admin/policies/PAYMENT_REFUND')

    // تنبيه أن النصوص مسودات للمراجعة.
    expect(screen.getByText('النصوص مسودات للمراجعة')).toBeInTheDocument()
  })

  it('shows only the tabs the capabilities allow', async () => {
    installFakeSupabase({
      rpc: {
        admin_list_policies: () => LIST,
        admin_policy_consent_stats: () => STATS,
        admin_list_policy_consents: () => [],
      },
    })
    const view = renderAdmin(<PoliciesPage />, { route: '/admin/policies', path: '/admin/policies', whoami: moderator(['policies.view']) })
    const tabs = await screen.findAllByRole('tab')
    expect(tabs.map((t) => t.textContent)).toEqual(['السياسات', 'بيانات المنشأة'])
    view.unmount()

    renderAdmin(<PoliciesPage />, { route: '/admin/policies', path: '/admin/policies', whoami: moderator(['policies.consents.read']) })
    expect(await screen.findByRole('heading', { name: 'الموافقة قبل الدفع' })).toBeInTheDocument()
    expect(screen.queryByRole('tab')).not.toBeInTheDocument()
    expect(screen.queryByRole('table', { name: 'السياسات القانونية والتجارية' })).not.toBeInTheDocument()
    // دون settings.manage لا زر تبديل.
    expect(screen.queryByRole('button', { name: 'تفعيل الإلزام' })).not.toBeInTheDocument()
  })
})

describe('PolicyEditorPage', () => {
  it('saves a first draft without a lock version, then shows the lock', async () => {
    const fake = setupEditor(policy('PAYMENT_REFUND'))
    renderAdmin(<PolicyEditorPage />, editorRoute('PAYMENT_REFUND'))

    expect(await screen.findByRole('heading', { name: 'مسودة جديدة' })).toBeInTheDocument()
    const save = screen.getByRole('button', { name: 'حفظ المسودة' })
    expect(save).toBeDisabled()

    // عنوان المسودة الجديدة يبدأ باسم السياسة.
    expect(screen.getByLabelText(/^العنوان/)).toHaveValue('سياسة الدفع والاسترداد')
    await userEvent.click(screen.getByLabelText(/^النص/))
    await userEvent.paste(VALID)
    await userEvent.click(save)

    await waitFor(() =>
      expect(fake.rpcCalls('admin_save_policy_draft')).toEqual([
        {
          p_kind: 'PAYMENT_REFUND',
          p_title: 'سياسة الدفع والاسترداد',
          p_content: VALID,
          p_summary: '',
          p_change_summary: '',
          p_requires_reconsent: false,
        },
      ]),
    )
    expect(await screen.findByText('حُفظت المسودة. لا تظهر للعامة قبل اعتمادها ونشرها.')).toBeInTheDocument()
    expect(await screen.findByText(/القفل 1/)).toBeInTheDocument()
    // المعاينة تعرض النص المنسق.
    const preview = screen.getByRole('complementary', { name: 'المعاينة' })
    expect(within(preview).getByRole('heading', { name: 'الرسوم' })).toBeInTheDocument()
  })

  it('keeps the local text and explains a concurrent save (VERSION_CHANGED)', async () => {
    const fake = setupEditor(policy('ADVERTISING', { draft: draft('ADVERTISING', { lock_version: 2 }) }), { conflictWith: 'other@example.test' })
    renderAdmin(<PolicyEditorPage />, editorRoute('ADVERTISING'))

    const content = await screen.findByLabelText(/^النص/)
    await userEvent.click(content)
    await userEvent.paste('\n\nفقرة مضافة محليًا.')
    await userEvent.click(screen.getByRole('button', { name: 'حفظ المسودة' }))

    const alert = await screen.findByText('تغيرت المسودة في الخادم')
    expect(alert.closest('[role="alert"], .alert') ?? alert.parentElement!).toHaveTextContent('other@example.test')
    expect(fake.rpcCalls('admin_save_policy_draft')[0]).toMatchObject({ p_kind: 'ADVERTISING', p_expected_lock_version: 2 })
    expect((content as HTMLTextAreaElement).value).toContain('فقرة مضافة محليًا.')
  })

  it('blocks publishing a draft that still has [[...]] placeholders', async () => {
    const fake = setupEditor(LIST[0]!)
    renderAdmin(<PolicyEditorPage />, editorRoute('TERMS'))

    await userEvent.click(await screen.findByRole('button', { name: 'اعتماد ونشر…' }))
    const dialog = await screen.findByRole('dialog')
    expect(within(dialog).getByText('لا يمكن النشر بعد')).toBeInTheDocument()
    expect(within(dialog).getByText('في النص علامات [[...]] لم تستكمل؛ لا ينشر قبل استكمالها.')).toBeInTheDocument()
    expect(within(dialog).getByText('ملخص التعديلات إلزامي عند نشر إصدار جديد.')).toBeInTheDocument()
    await userEvent.click(within(dialog).getByLabelText('راجعت النص كاملًا، وأؤكد أن مالك المنشأة اعتمده للنشر.'))
    expect(within(dialog).getByRole('button', { name: 'نشر الإصدار 2' })).toBeDisabled()
    expect(fake.rpcCalls('admin_publish_policy')).toEqual([])
  })

  it('publishes the saved draft only after the owner-approval confirmation', async () => {
    const fake = setupEditor(policy('ADVERTISING', { draft: draft('ADVERTISING') }))
    renderAdmin(<PolicyEditorPage />, editorRoute('ADVERTISING'))

    await userEvent.click(await screen.findByRole('button', { name: 'اعتماد ونشر…' }))
    const dialog = await screen.findByRole('dialog')
    const publish = within(dialog).getByRole('button', { name: 'نشر الإصدار 1' })
    expect(publish).toBeDisabled()
    expect(within(dialog).queryByText('لا يمكن النشر بعد')).not.toBeInTheDocument()

    await userEvent.click(within(dialog).getByLabelText('راجعت النص كاملًا، وأؤكد أن مالك المنشأة اعتمده للنشر.'))
    await userEvent.click(publish)
    await waitFor(() => expect(fake.rpcCalls('admin_publish_policy')).toEqual([{ p_kind: 'ADVERTISING', p_expected_lock_version: 1 }]))
    expect(await screen.findByText('نُشر الإصدار 1. يظهر في الموقع والتطبيق خلال دقيقة.')).toBeInTheDocument()
  })

  it('is read-only for policies.view: no save, no publish', async () => {
    setupEditor(policy('ADVERTISING', { draft: draft('ADVERTISING') }))
    renderAdmin(<PolicyEditorPage />, { ...editorRoute('ADVERTISING'), whoami: moderator(['policies.view']) })

    expect(await screen.findByText('العرض للاطلاع فقط: التحرير لمن يملك صلاحية تحرير السياسات.')).toBeInTheDocument()
    expect(screen.getByLabelText(/^النص/)).toBeDisabled()
    expect(screen.queryByRole('button', { name: 'حفظ المسودة' })).not.toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'اعتماد ونشر…' })).not.toBeInTheDocument()
  })

  it('an editor without publish rights can save but not publish', async () => {
    setupEditor(policy('ADVERTISING', { draft: draft('ADVERTISING') }))
    renderAdmin(<PolicyEditorPage />, { ...editorRoute('ADVERTISING'), whoami: moderator(['policies.edit']) })
    expect(await screen.findByRole('button', { name: 'حفظ المسودة' })).toBeInTheDocument()
    expect(screen.queryByRole('heading', { name: 'الاعتماد والنشر' })).not.toBeInTheDocument()
  })

  it('rejects an unknown kind in the URL', async () => {
    installFakeSupabase({ rpc: {} })
    renderAdmin(<PolicyEditorPage />, { route: '/admin/policies/NOPE', path: '/admin/policies/:kind' })
    expect(await screen.findByText('لا توجد سياسة بهذا الاسم.')).toBeInTheDocument()
  })
})

const STATS: ConsentStats = {
  generated_at: AT,
  profiles_total: 40,
  require_payment_consent: false,
  items: [
    {
      kind: 'TERMS',
      document_id: 1,
      version: 1,
      account_consent_required: true,
      baseline_version: 1,
      account_consents_current: 30,
      users_satisfied: 30,
      payment_acceptances_30d: 0,
      payment_acceptances_total: 0,
    },
  ],
}

const CONSENT: ConsentRecord = {
  id: 7,
  user_id: 'a1b2c3d4-0000-4000-8000-0000000000aa',
  user_display_name: 'معلن تجريبي',
  document_id: 9,
  kind: 'PAYMENT_REFUND',
  version: 2,
  accepted_at: AT,
  context: 'PAYMENT',
  channel: 'ANDROID',
  listing_id: 'a1b2c3d4-0000-4000-8000-000000000001',
  quoted_amount_halalas: 2300,
  quoted_period_days: 30,
}

describe('ConsentsTab', () => {
  it('toggles payment consent enforcement after confirmation (settings.manage) and lists consents', async () => {
    let required = false
    const fake = installFakeSupabase({
      rpc: {
        admin_list_policies: () => LIST,
        admin_policy_consent_stats: () => ({ ...STATS, require_payment_consent: required }),
        admin_list_policy_consents: () => [CONSENT],
        admin_set_payment_policy_consent: ({ p_required }) => {
          required = p_required as boolean
          return { enforce_payment: true, amount_halalas: 2300, currency: 'SAR', period_days: 30, require_policy_consent: required, updated_at: AT }
        },
      },
    })
    renderAdmin(<PoliciesPage />, {
      route: '/admin/policies?tab=consents',
      path: '/admin/policies',
      whoami: moderator(['policies.view', 'policies.consents.read', 'settings.manage', 'listings.review']),
    })

    const log = await screen.findByRole('table', { name: 'سجل الموافقات' })
    expect(within(log).getByText('قبل الدفع')).toBeInTheDocument()
    expect(within(log).getByText('أندرويد')).toBeInTheDocument()
    expect(within(log).getByText(/23 ر.س \/ 30 يومًا/)).toBeInTheDocument()
    expect(fake.rpcCalls('admin_list_policy_consents')[0]).toEqual({ p_limit: CONSENTS_PAGE })

    expect(screen.getByText('فعّله بعد صدور تطبيق الجوال الذي يسجل الموافقة')).toBeInTheDocument()
    await userEvent.click(screen.getByRole('button', { name: 'تفعيل الإلزام' }))
    const dialog = await screen.findByRole('dialog')
    await userEvent.click(within(dialog).getByRole('button', { name: 'تفعيل' }))
    await waitFor(() => expect(fake.rpcCalls('admin_set_payment_policy_consent')).toEqual([{ p_required: true }]))
    expect(await screen.findByRole('button', { name: 'إيقاف الإلزام' })).toBeInTheDocument()
  })

  it('filters the log by context and validates the user id', async () => {
    const fake = installFakeSupabase({
      rpc: {
        admin_policy_consent_stats: () => STATS,
        admin_list_policy_consents: () => [],
      },
    })
    renderAdmin(<PoliciesPage />, { route: '/admin/policies', path: '/admin/policies', whoami: moderator(['policies.consents.read']) })
    expect(await screen.findByText('لا توجد موافقات مطابقة.')).toBeInTheDocument()

    await userEvent.type(screen.getByLabelText('معرف المستخدم'), 'abc')
    await userEvent.click(screen.getByRole('button', { name: 'تطبيق' }))
    expect(await screen.findByText('أدخل معرف المستخدم كاملًا (UUID).')).toBeInTheDocument()

    await userEvent.clear(screen.getByLabelText('معرف المستخدم'))
    await userEvent.selectOptions(screen.getByLabelText('السياق'), 'PAYMENT')
    await userEvent.click(screen.getByRole('button', { name: 'تطبيق' }))
    await waitFor(() => expect(fake.rpcCalls('admin_list_policy_consents').at(-1)).toEqual({ p_context: 'PAYMENT', p_limit: CONSENTS_PAGE }))
  })
})

const PROFILE: BusinessProfile = {
  platform_name: 'نوادر الإبل',
  legal_name: null,
  trade_name: null,
  cr_number: null,
  unified_number: null,
  vat_number: null,
  national_address: null,
  email: 'info@nawaderalibil.com',
  phone: null,
  whatsapp: null,
  working_hours: null,
  website: 'https://nawaderalibil.com',
  updated_at: AT,
  updated_by: null,
  updated_by_email: null,
}

describe('BusinessProfileTab', () => {
  it('warns about missing launch data, validates locally and saves with the concurrency stamp', async () => {
    let profile = { ...PROFILE }
    const fake = installFakeSupabase({
      rpc: {
        admin_list_policies: () => LIST,
        admin_get_business_profile: () => profile,
        admin_update_business_profile: ({ p_profile }) => {
          profile = { ...profile, ...(p_profile as Partial<BusinessProfile>), updated_at: '2026-12-16T10:00:00+00:00' }
          return profile
        },
      },
    })
    renderAdmin(<PoliciesPage />, { route: '/admin/policies?tab=business', path: '/admin/policies' })

    expect(await screen.findByText('بيانات ناقصة قبل التفعيل التجاري')).toBeInTheDocument()
    const cr = screen.getByLabelText(/رقم السجل التجاري/)
    await userEvent.type(cr, '123')
    await userEvent.click(screen.getByRole('button', { name: 'حفظ البيانات' }))
    expect(await screen.findByText('رقم السجل 10 أرقام.')).toBeInTheDocument()
    expect(fake.rpcCalls('admin_update_business_profile')).toEqual([])

    await userEvent.clear(cr)
    await userEvent.type(cr, '1010000000')
    await userEvent.click(screen.getByRole('button', { name: 'حفظ البيانات' }))
    await waitFor(() =>
      expect(fake.rpcCalls('admin_update_business_profile')).toEqual([
        {
          p_profile: {
            platform_name: 'نوادر الإبل',
            legal_name: null,
            trade_name: null,
            cr_number: '1010000000',
            unified_number: null,
            vat_number: null,
            national_address: null,
            email: 'info@nawaderalibil.com',
            phone: null,
            whatsapp: null,
            working_hours: null,
            website: 'https://nawaderalibil.com',
          },
          p_expected_updated_at: AT,
        },
      ]),
    )
    expect(await screen.findByText('حُفظت بيانات المنشأة. تظهر في الصفحات العامة خلال دقيقة.')).toBeInTheDocument()
  })

  it('is read-only without policies.publish', async () => {
    installFakeSupabase({ rpc: { admin_list_policies: () => LIST, admin_get_business_profile: () => PROFILE } })
    renderAdmin(<PoliciesPage />, { route: '/admin/policies?tab=business', path: '/admin/policies', whoami: moderator(['policies.view', 'policies.edit']) })
    expect(await screen.findByLabelText(/رقم السجل التجاري/)).toBeDisabled()
    expect(screen.queryByRole('button', { name: 'حفظ البيانات' })).not.toBeInTheDocument()
  })
})
