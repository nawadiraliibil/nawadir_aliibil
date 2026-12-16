import { useState, type FormEvent } from 'react'
import { Link } from 'react-router'
import { useAuth } from '@admin/auth/AuthContext'
import { formatDateTime, formatNumber, shortId } from '@admin/lib/format'
import { formatDays, formatSar } from '../payments/logic'
import {
  Alert,
  Badge,
  Button,
  Card,
  ConfirmDialog,
  DataTable,
  EmptyState,
  ErrorState,
  LoadMore,
  Loading,
  SelectField,
  TextField,
  useNotify,
  type Column,
} from '@admin/ui'
import { useConsentStats, useConsents, useSetPaymentConsent } from './api'
import { CHANNEL_LABELS, CONTEXT_LABELS, KIND_LABELS } from './logic'
import type { ConsentFilters, ConsentRecord, ConsentStats } from './types'

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

function percent(part: number | null, total: number): string {
  if (part === null || total <= 0) return ''
  return ` (${Math.round((part / total) * 100)}%)`
}

function StatsCard({ stats }: { stats: ConsentStats }) {
  return (
    <Card title="الموافقات على الإصدارات السارية">
      <p className="small muted">
        عدد الحسابات: {formatNumber(stats.profiles_total)}. «المستوفون» من وافق على الإصدار الأساس الذي يطلب الموافقة أو أحدث منه. حُسبت في{' '}
        {formatDateTime(stats.generated_at)}.
      </p>
      {stats.items.length === 0 ? (
        <EmptyState title="لا توجد إصدارات سارية بعد." />
      ) : (
        <div className="table-wrap">
          <table className="table">
            <caption className="sr-only">إحصاءات الموافقات</caption>
            <thead>
              <tr>
                <th scope="col">السياسة</th>
                <th scope="col" className="cell-num">
                  الإصدار
                </th>
                <th scope="col" className="cell-num">
                  موافقات الحساب على هذا الإصدار
                </th>
                <th scope="col" className="cell-num">
                  المستوفون
                </th>
                <th scope="col" className="cell-num">
                  موافقات الدفع (30 يومًا / الكل)
                </th>
              </tr>
            </thead>
            <tbody>
              {stats.items.map((it) => (
                <tr key={it.document_id}>
                  <td>{KIND_LABELS[it.kind] ?? it.kind}</td>
                  <td className="cell-num">{it.version}</td>
                  <td className="cell-num">{it.account_consent_required ? formatNumber(it.account_consents_current) : '—'}</td>
                  <td className="cell-num">
                    {it.users_satisfied === null ? '—' : `${formatNumber(it.users_satisfied)}${percent(it.users_satisfied, stats.profiles_total)}`}
                  </td>
                  <td className="cell-num">
                    {formatNumber(it.payment_acceptances_30d)} / {formatNumber(it.payment_acceptances_total)}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </Card>
  )
}

function PaymentConsentCard({ required }: { required: boolean }) {
  const { can } = useAuth()
  const canManage = can('settings.manage')
  const notify = useNotify()
  const mutation = useSetPaymentConsent()
  const [open, setOpen] = useState(false)

  return (
    <Card
      title="الموافقة قبل الدفع"
      actions={
        canManage && (
          <Button variant={required ? 'danger' : 'primary'} size="sm" onClick={() => setOpen(true)}>
            {required ? 'إيقاف الإلزام' : 'تفعيل الإلزام'}
          </Button>
        )
      }
    >
      <p>
        الحالة: {required ? <Badge tone="success">مفعّل: يرفض الخادم بدء الدفع دون موافقة مسجلة</Badge> : <Badge tone="neutral">غير مفعّل</Badge>}
      </p>
      <p className="small muted">
        عند التفعيل يشترط الخادم قبل كل دفعة موافقة المعلن على الإصدارين الساريين من الشروط والأحكام وسياسة الدفع والاسترداد، بالسعر والمدة المعروضين، خلال آخر 60
        دقيقة، ويربطها بالدفعة والإعلان.
      </p>
      {!required && (
        <Alert tone="warning" title="فعّله بعد صدور تطبيق الجوال الذي يسجل الموافقة">
          إصدارات التطبيق الحالية لا ترسل الموافقة؛ تفعيل الإلزام قبل صدور التحديث يمنع مستخدميها من الدفع. يشترط التفعيل نشر النصين نهائيين (لا نص مؤقت).
        </Alert>
      )}
      <ConfirmDialog
        open={open}
        title={required ? 'إيقاف إلزام الموافقة قبل الدفع' : 'تفعيل إلزام الموافقة قبل الدفع'}
        message={
          required
            ? 'بعد الإيقاف يبدأ الدفع دون موافقة مسجلة (تبقى الموافقات المرسلة تسجل). يُسجل الإجراء في سجل الإجراءات.'
            : 'بعد التفعيل يرفض الخادم بدء أي دفعة دون موافقة مسجلة على الإصدارات السارية. تأكد أن تحديث التطبيق منشور في المتجرين.'
        }
        confirmLabel={required ? 'إيقاف' : 'تفعيل'}
        tone={required ? 'danger' : 'primary'}
        noteLabel="ملاحظة (اختيارية)"
        noteMax={500}
        onClose={() => setOpen(false)}
        onConfirm={async (note) => {
          await mutation.mutateAsync({ required: !required, note: note ?? '' })
          notify.success(required ? 'أوقف الإلزام.' : 'فُعّل الإلزام.')
        }}
      />
    </Card>
  )
}

function ConsentLog() {
  const { can } = useAuth()
  const canAccounts = can('accounts.manage')
  const canListings = can(['listings.review', 'listings.hide'])
  const [draft, setDraft] = useState<ConsentFilters>({ context: '', user_id: '' })
  const [filters, setFilters] = useState<ConsentFilters>({ context: '', user_id: '' })
  const [userError, setUserError] = useState<string | null>(null)
  const q = useConsents(filters, true)

  function apply(e: FormEvent) {
    e.preventDefault()
    const user = draft.user_id.trim()
    if (user && !UUID.test(user)) {
      setUserError('أدخل معرف المستخدم كاملًا (UUID).')
      return
    }
    setUserError(null)
    setFilters({ context: draft.context, user_id: user })
  }

  const rows = q.data?.pages.flat() ?? []
  const columns: Column<ConsentRecord>[] = [
    { key: 'at', header: 'الوقت', render: (r) => <span className="small">{formatDateTime(r.accepted_at)}</span> },
    {
      key: 'user',
      header: 'المستخدم',
      render: (r) => (
        <span className="small">
          {r.user_display_name ?? 'بلا اسم'}{' '}
          {canAccounts ? (
            <Link className="mono" to={`/admin/accounts/${r.user_id}`}>
              {shortId(r.user_id)}
            </Link>
          ) : (
            <span className="mono muted">{shortId(r.user_id)}</span>
          )}
        </span>
      ),
    },
    {
      key: 'policy',
      header: 'السياسة والإصدار',
      render: (r) => (
        <span className="small">
          {KIND_LABELS[r.kind] ?? r.kind} — {r.version}
        </span>
      ),
    },
    { key: 'context', header: 'السياق', render: (r) => <span className="small">{CONTEXT_LABELS[r.context] ?? r.context}</span> },
    { key: 'channel', header: 'القناة', render: (r) => <span className="small">{r.channel ? CHANNEL_LABELS[r.channel] : 'غير محددة'}</span> },
    {
      key: 'ref',
      header: 'المرجع',
      render: (r) =>
        r.context === 'PAYMENT' && r.listing_id ? (
          <span className="small">
            {canListings ? (
              <Link className="mono" to={`/admin/listings/${r.listing_id}`}>
                {shortId(r.listing_id)}
              </Link>
            ) : (
              <span className="mono">{shortId(r.listing_id)}</span>
            )}{' '}
            — {formatSar(r.quoted_amount_halalas)} / {r.quoted_period_days === null ? '—' : formatDays(r.quoted_period_days)}
          </span>
        ) : (
          <span className="muted">—</span>
        ),
    },
  ]

  return (
    <Card title="سجل الموافقات">
      <p className="small muted">سجل للإضافة فقط: لا يعدل ولا يحذف إلا بحذف الحساب نفسه. لا يعرض أرقام الهواتف.</p>
      <form className="filters" onSubmit={apply} aria-label="تصفية الموافقات">
        <SelectField
          label="السياق"
          value={draft.context}
          onChange={(e) => setDraft((d) => ({ ...d, context: e.target.value as ConsentFilters['context'] }))}
        >
          <option value="">الكل</option>
          <option value="ACCOUNT">{CONTEXT_LABELS.ACCOUNT}</option>
          <option value="PAYMENT">{CONTEXT_LABELS.PAYMENT}</option>
        </SelectField>
        <TextField
          label="معرف المستخدم"
          className="ltr"
          value={draft.user_id}
          error={userError}
          placeholder="xxxxxxxx-xxxx-…"
          onChange={(e) => setDraft((d) => ({ ...d, user_id: e.target.value }))}
        />
        <Button type="submit">تطبيق</Button>
      </form>
      {q.isPending ? (
        <Loading />
      ) : q.isError && rows.length === 0 ? (
        <ErrorState error={q.error} onRetry={() => void q.refetch()} />
      ) : (
        <>
          <DataTable columns={columns} rows={rows} rowKey={(r) => String(r.id)} caption="سجل الموافقات" empty={<EmptyState title="لا توجد موافقات مطابقة." />} />
          {q.isFetchNextPageError && !q.isFetchingNextPage && (
            <ErrorState title="تعذر تحميل المزيد" error={q.error} onRetry={() => void q.fetchNextPage()} />
          )}
          <LoadMore
            hasMore={Boolean(q.hasNextPage) && !(q.isFetchNextPageError && !q.isFetchingNextPage)}
            loading={q.isFetchingNextPage}
            onClick={() => void q.fetchNextPage()}
          />
        </>
      )}
    </Card>
  )
}

/** إحصاءات الموافقات وسجلها وإلزام الموافقة قبل الدفع (policies.consents.read؛ التبديل settings.manage). */
export function ConsentsTab() {
  const stats = useConsentStats(true)
  return (
    <>
      {stats.isPending ? (
        <Loading />
      ) : stats.isError ? (
        <ErrorState error={stats.error} onRetry={() => void stats.refetch()} />
      ) : (
        <>
          <PaymentConsentCard required={stats.data.require_payment_consent} />
          <StatsCard stats={stats.data} />
        </>
      )}
      <ConsentLog />
    </>
  )
}
