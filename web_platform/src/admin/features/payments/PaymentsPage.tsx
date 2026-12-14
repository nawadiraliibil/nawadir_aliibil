import { useEffect, useMemo, useState, type FormEvent } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router'
import { useInfiniteQuery } from '@tanstack/react-query'
import { useCan } from '@admin/auth/AuthContext'
import { CAPABILITY_LABELS } from '@admin/lib/capabilities'
import { formatDate, formatDateTime, formatNumber } from '@admin/lib/format'
import { LISTING_STATUS_LABELS, label } from '@admin/lib/labels'
import {
  Alert,
  Badge,
  Button,
  Card,
  CheckboxField,
  ConfirmDialog,
  DataTable,
  EmptyState,
  ErrorState,
  KeyValue,
  LoadMore,
  Loading,
  PageHeader,
  SelectField,
  TextField,
  useNotify,
  type Column,
} from '@admin/ui'
import { fetchPaymentsPage, nextPaymentCursor, paymentKeys, usePaymentSettings, usePaymentStats, useUpdatePaymentSettings } from './api'
import {
  NOTE_MAX,
  PAYMENT_STATUS_LABELS,
  PAYMENT_STATUS_TONES,
  describeChanges,
  formatDays,
  formatSar,
  halalasToSarText,
  monthLabel,
  parsePeriodDays,
  parseSarToHalalas,
} from './logic'
import type { PaymentCursor, PaymentFilters, PaymentItem, PaymentSettings, PaymentStats, PaymentStatus } from './types'

const LISTING_CAPS = ['listings.review', 'listings.hide'] as const

/** المدفوعات والاشتراكات (TEAM-DEC-019، INT-012، العقد 1.8.0). */
export default function PaymentsPage() {
  const canRead = useCan('payments.read')
  const canEdit = useCan('settings.manage')

  return (
    <div className="page">
      <PageHeader
        title="المدفوعات والاشتراكات"
        description="اشتراك النشر لكل إعلان يُدفع من التطبيق عبر ميسر. هنا إعدادات الدفع والإيراد وسجل الدفعات؛ لا بيانات بطاقات في النظام."
      />
      <SettingsCard canEdit={canEdit} />
      {canRead ? (
        <>
          <StatsSection />
          <PaymentsList />
        </>
      ) : (
        <Alert tone="info" title="الإيراد وسجل الدفعات">
          متاحان لمن يملك صلاحية «{CAPABILITY_LABELS['payments.read']}».
        </Alert>
      )}
    </div>
  )
}

// ---------------------------------------------------------------- الإعدادات

function SettingsCard({ canEdit }: { canEdit: boolean }) {
  const query = usePaymentSettings()
  return (
    <Card title="إعدادات الدفع">
      {query.isPending ? (
        <Loading />
      ) : query.isError ? (
        <ErrorState error={query.error} onRetry={() => void query.refetch()} title="تعذر تحميل إعدادات الدفع" />
      ) : (
        <div className="stack">
          <KeyValue
            items={[
              {
                label: 'إلزام الدفع قبل النشر',
                value: query.data.enforce_payment ? <Badge tone="success">مفعل</Badge> : <Badge>متوقف</Badge>,
              },
              { label: 'مبلغ الاشتراك', value: formatSar(query.data.amount_halalas) },
              { label: 'مدة الاشتراك', value: formatDays(query.data.period_days) },
              { label: 'آخر تعديل', value: formatDateTime(query.data.updated_at) },
            ]}
          />
          {canEdit ? (
            <SettingsForm current={query.data} />
          ) : (
            <p className="muted small">التعديل لمن يملك صلاحية «{CAPABILITY_LABELS['settings.manage']}».</p>
          )}
        </div>
      )}
    </Card>
  )
}

interface FormErrors {
  amount?: string
  period?: string
}

function SettingsForm({ current }: { current: PaymentSettings }) {
  const notify = useNotify()
  const save = useUpdatePaymentSettings()
  const [enforce, setEnforce] = useState(current.enforce_payment)
  const [amount, setAmount] = useState(halalasToSarText(current.amount_halalas))
  const [period, setPeriod] = useState(String(current.period_days))
  const [errors, setErrors] = useState<FormErrors>({})
  const [pending, setPending] = useState<{ enforce_payment: boolean; amount_halalas: number; period_days: number } | null>(null)

  useEffect(() => {
    setEnforce(current.enforce_payment)
    setAmount(halalasToSarText(current.amount_halalas))
    setPeriod(String(current.period_days))
    setErrors({})
  }, [current])

  const dirty =
    enforce !== current.enforce_payment || amount.trim() !== halalasToSarText(current.amount_halalas) || period.trim() !== String(current.period_days)

  function onSubmit(e: FormEvent) {
    e.preventDefault()
    const a = parseSarToHalalas(amount)
    const p = parsePeriodDays(period)
    const next: FormErrors = {}
    if (a.error) next.amount = a.error
    if (p.error) next.period = p.error
    setErrors(next)
    if (a.value === undefined || p.value === undefined) return
    const values = { enforce_payment: enforce, amount_halalas: a.value, period_days: p.value }
    if (describeChanges(current, values).length === 0) return
    setPending(values)
  }

  const changes = pending ? describeChanges(current, pending) : []
  const enforcementChanged = pending !== null && pending.enforce_payment !== current.enforce_payment

  return (
    <>
      <form className="filters" onSubmit={onSubmit} noValidate aria-label="تعديل إعدادات الدفع">
        <CheckboxField
          label="إلزام الدفع قبل نشر الإعلانات الجديدة"
          checked={enforce}
          onChange={(e) => setEnforce(e.target.checked)}
          hint="عند الإيقاف ينشر المعلنون دون دفع، ولا يؤرشف الإعلان المنتهي اشتراكه."
        />
        <TextField
          label="مبلغ الاشتراك (ريال)"
          inputMode="decimal"
          value={amount}
          onChange={(e) => setAmount(e.target.value)}
          error={errors.amount}
          hint="من 1 إلى 10,000 ريال. يسري على الدفعات الجديدة فقط."
        />
        <TextField
          label="مدة الاشتراك (يوم)"
          inputMode="numeric"
          value={period}
          onChange={(e) => setPeriod(e.target.value)}
          error={errors.period}
          hint="من 1 إلى 366 يومًا لكل دفعة."
        />
        <Button type="submit" variant="primary" disabled={!dirty}>
          حفظ الإعدادات…
        </Button>
      </form>

      <ConfirmDialog
        open={pending !== null}
        title="تعديل إعدادات الدفع"
        tone={enforcementChanged ? 'danger' : 'primary'}
        message={
          <div className="stack">
            <ul>
              {changes.map((c) => (
                <li key={c}>{c}</li>
              ))}
            </ul>
            {enforcementChanged && pending?.enforce_payment && (
              <p>
                سيُطلب من المعلن سداد الاشتراك قبل نشر أي مسودة جديدة. فعّله بعد نشر إصدار التطبيق الذي يدعم الدفع؛ الإصدار الأقدم يعرض
                رسالة عامة عند الرفض.
              </p>
            )}
            {enforcementChanged && !pending?.enforce_payment && <p>سيتمكن المعلنون من النشر دون دفع، ولا تؤرشف الإعلانات المنتهي اشتراكها.</p>}
            <p className="small muted">يسري التعديل فورًا ويُسجل في سجل الإجراءات.</p>
          </div>
        }
        confirmLabel="تأكيد التعديل"
        noteLabel="سبب التعديل (اختياري)"
        noteHint="للسجل الداخلي فقط."
        noteMax={NOTE_MAX}
        onClose={() => setPending(null)}
        onConfirm={async (note) => {
          if (!pending) return
          await save.mutateAsync({ ...pending, note })
          notify.success('حُفظت إعدادات الدفع.')
          setPending(null)
        }}
      />
    </>
  )
}

// ---------------------------------------------------------------- الإيراد

function Tile({ label: title, value, hint, testId }: { label: string; value: string; hint?: string; testId: string }) {
  return (
    <div className="stat">
      <div className="stat-label">{title}</div>
      <div className="stat-value" data-testid={testId}>
        {value}
      </div>
      {hint && <div className="stat-hint">{hint}</div>}
    </div>
  )
}

function StatsSection() {
  const query = usePaymentStats(true)
  if (query.isPending) return <Loading label="جارٍ حساب الإيراد…" />
  if (query.isError) return <ErrorState error={query.error} onRetry={() => void query.refetch()} title="تعذر تحميل ملخص الإيراد" />
  return <StatsView stats={query.data} />
}

function StatsView({ stats }: { stats: PaymentStats }) {
  const { revenue, subscriptions: subs } = stats
  const enforced = stats.settings.enforce_payment
  const months = [...stats.monthly].reverse()

  return (
    <>
      {enforced && subs.overdue_published > 0 && (
        <Alert tone="warning" title="إعلانات منشورة انتهى اشتراكها">
          {formatNumber(subs.overdue_published)} من الإعلانات المنشورة انتهى اشتراكها ولم تؤرشف بعد. الأرشفة تجريها مهمة دورية في الخادم
          (expire_unpaid_listings)؛ بقاء هذا العدد يعني أنها لم تعمل بعد.
        </Alert>
      )}
      {enforced && stats.published_without_subscription > 0 && (
        <Alert tone="info" title="منشور قبل تفعيل الدفع">
          {formatNumber(stats.published_without_subscription)} من الإعلانات المنشورة بلا اشتراك قط (نشرت قبل تفعيل الدفع). لا تؤرشف ولا يطالب
          أصحابها حتى يُتخذ قرار بشأنها.
        </Alert>
      )}

      <Card title="الإيراد والاشتراكات">
        <div className="stack">
          <div className="grid grid-3">
            <Tile
              label="إيراد الشهر الجاري"
              value={formatSar(revenue.month_halalas)}
              hint={`${formatNumber(revenue.month_count)} دفعة منذ ${formatDate(stats.month_start)}`}
              testId="revenue-month"
            />
            <Tile label="آخر 30 يومًا" value={formatSar(revenue.last_30d_halalas)} testId="revenue-30d" />
            <Tile label="الإجمالي" value={formatSar(revenue.total_halalas)} hint={`${formatNumber(revenue.total_count)} دفعة مؤكدة`} testId="revenue-total" />
            <Tile
              label="اشتراكات سارية"
              value={formatNumber(subs.active)}
              hint={`${formatNumber(subs.expiring_7d)} تنتهي خلال 7 أيام`}
              testId="subs-active"
            />
            <Tile label="مؤرشفة لانتهاء الاشتراك" value={formatNumber(subs.auto_expired)} hint="تعود منشورة عند التجديد" testId="subs-expired" />
            <Tile
              label="دفعات لم تكتمل"
              value={formatNumber(stats.initiated_24h)}
              hint="آخر 24 ساعة: فُتحت صفحة الدفع ولم تكتمل"
              testId="initiated-24h"
            />
          </div>
          <DataTable
            caption="الإيراد الشهري (آخر ستة أشهر، بتوقيت الرياض)"
            columns={[
              { key: 'month', header: 'الشهر', render: (m) => monthLabel(m.month) },
              { key: 'count', header: 'الدفعات', render: (m) => formatNumber(m.count) },
              { key: 'amount', header: 'الإيراد', render: (m) => formatSar(m.amount_halalas) },
            ]}
            rows={months}
            rowKey={(m) => m.month}
            empty={<EmptyState title="لا بيانات" />}
          />
          <p className="small muted">محسوب في {formatDateTime(stats.as_of)}. المبالغ إجمالية كما دفعها المعلنون، قبل رسوم بوابة الدفع.</p>
        </div>
      </Card>
    </>
  )
}

// ---------------------------------------------------------------- الدفعات

const STATUSES: PaymentStatus[] = ['PAID', 'INITIATED']

function sanitizeStatus(raw: string | null): '' | PaymentStatus {
  return raw && (STATUSES as string[]).includes(raw) ? (raw as PaymentStatus) : ''
}

function PaymentsList() {
  const navigate = useNavigate()
  const canListings = useCan(LISTING_CAPS)
  const canAccounts = useCan('accounts.manage')
  const [params, setParams] = useSearchParams()
  const status = sanitizeStatus(params.get('status'))
  const q = (params.get('q') ?? '').trim()
  const filters = useMemo<PaymentFilters>(() => ({ status, q }), [status, q])
  const [search, setSearch] = useState(q)
  useEffect(() => setSearch(q), [q])

  const query = useInfiniteQuery({
    queryKey: paymentKeys.list(filters),
    initialPageParam: null as PaymentCursor | null,
    queryFn: ({ pageParam }) => fetchPaymentsPage(filters, pageParam),
    getNextPageParam: (last) => nextPaymentCursor(last),
  })

  function update(next: Partial<PaymentFilters>) {
    const merged = { ...filters, ...next }
    const p = new URLSearchParams()
    if (merged.status) p.set('status', merged.status)
    if (merged.q.trim()) p.set('q', merged.q.trim())
    setParams(p, { replace: true })
  }

  const rows = query.data?.pages.flat() ?? []
  const filtered = Boolean(status || q)

  const columns: Column<PaymentItem>[] = [
    { key: 'created', header: 'التاريخ', render: (r) => <span className="small">{formatDateTime(r.created_at)}</span> },
    { key: 'status', header: 'الحالة', render: (r) => <Badge tone={PAYMENT_STATUS_TONES[r.status]}>{PAYMENT_STATUS_LABELS[r.status]}</Badge> },
    {
      key: 'amount',
      header: 'المبلغ',
      render: (r) => (
        <span>
          {formatSar(r.amount_halalas)} <span className="muted small">/ {formatDays(r.period_days)}</span>
        </span>
      ),
    },
    {
      key: 'listing',
      header: 'الإعلان',
      render: (r) => {
        const title = r.title || 'بلا عنوان'
        return (
          <div className="stack" style={{ gap: 2 }}>
            {canListings ? (
              <Link to={`/admin/listings/${r.listing_id}`} onClick={(e) => e.stopPropagation()}>
                {title}
              </Link>
            ) : (
              <span>{title}</span>
            )}
            <span className="muted small">
              {r.public_ref ? <span dir="ltr">{r.public_ref}</span> : null}
              {r.public_ref ? ' · ' : null}
              {r.listing_deleted ? 'محذوف' : label(LISTING_STATUS_LABELS, r.listing_status)}
            </span>
          </div>
        )
      },
    },
    {
      key: 'owner',
      header: 'المعلن',
      render: (r) => {
        const name = r.owner_display_name || 'بلا اسم'
        return canAccounts ? (
          <Link to={`/admin/accounts/${r.owner_id}`} onClick={(e) => e.stopPropagation()}>
            {name}
          </Link>
        ) : (
          name
        )
      },
    },
    { key: 'paid', header: 'تاريخ الدفع', render: (r) => <span className="small">{formatDateTime(r.paid_at)}</span> },
    {
      key: 'ref',
      header: 'مرجع ميسر',
      render: (r) => (
        <span className="small muted" dir="ltr">
          {r.moyasar_payment_id ?? r.moyasar_invoice_id ?? '—'}
        </span>
      ),
    },
  ]

  return (
    <Card title="سجل الدفعات">
      <div className="stack">
        <form
          className="filters"
          role="search"
          aria-label="تصفية الدفعات"
          onSubmit={(e) => {
            e.preventDefault()
            update({ q: search })
          }}
        >
          <SelectField label="الحالة" value={status} onChange={(e) => update({ status: sanitizeStatus(e.target.value) })}>
            <option value="">الكل</option>
            {STATUSES.map((s) => (
              <option key={s} value={s}>
                {PAYMENT_STATUS_LABELS[s]}
              </option>
            ))}
          </SelectField>
          <div className="field-grow">
            <TextField
              label="بحث"
              type="search"
              value={search}
              maxLength={100}
              onChange={(e) => setSearch(e.target.value)}
              placeholder="العنوان أو اسم المعلن أو المعرف العام أو مرجع ميسر"
              hint="المعرفات ومراجع ميسر تطابق كاملة."
            />
          </div>
          <div className="row">
            <Button type="submit" variant="primary">
              بحث
            </Button>
            {filtered && (
              <Button
                variant="ghost"
                onClick={() => {
                  setSearch('')
                  setParams(new URLSearchParams(), { replace: true })
                }}
              >
                مسح التصفية
              </Button>
            )}
          </div>
        </form>

        {query.isPending ? (
          <Loading label="جارٍ تحميل الدفعات…" />
        ) : query.isError && !query.data ? (
          <ErrorState error={query.error} onRetry={() => void query.refetch()} />
        ) : (
          <>
            <DataTable
              caption="دفعات الاشتراك"
              columns={columns}
              rows={rows}
              rowKey={(r) => r.id}
              onRowClick={canListings ? (r) => navigate(`/admin/listings/${r.listing_id}`) : undefined}
              empty={
                filtered ? (
                  <EmptyState title="لا دفعات مطابقة">جرب تغيير التصفية.</EmptyState>
                ) : (
                  <EmptyState title="لا دفعات بعد">تظهر هنا دفعات الاشتراك حين يبدأ المعلنون الدفع من التطبيق.</EmptyState>
                )
              }
            />
            {query.isFetchNextPageError && (
              <ErrorState title="تعذر تحميل الصفحة التالية" error={query.error} onRetry={() => void query.fetchNextPage()} />
            )}
            <LoadMore
              hasMore={Boolean(query.hasNextPage) && !query.isFetchNextPageError}
              loading={query.isFetchingNextPage}
              onClick={() => void query.fetchNextPage()}
            />
          </>
        )}
      </div>
    </Card>
  )
}
