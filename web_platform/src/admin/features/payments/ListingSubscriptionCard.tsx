import { CAPABILITY_LABELS } from '@admin/lib/capabilities'
import { formatDateTime, formatNumber } from '@admin/lib/format'
import { Alert, Badge, Card, DataTable, ErrorState, KeyValue, Loading } from '@admin/ui'
import { useListingSubscription } from './api'
import { PAYMENT_STATUS_LABELS, PAYMENT_STATUS_TONES, formatDays, formatSar } from './logic'
import type { ListingSubscription } from './types'

function StatusBadge({ s }: { s: ListingSubscription }) {
  if (s.active) return <Badge tone="success">ساري</Badge>
  if (s.paid_until) return <Badge tone="warning">منتهٍ</Badge>
  return <Badge>لا اشتراك</Badge>
}

/** اشتراك النشر لإعلان واحد في صفحة الإعلان (admin_get_listing_subscription، العقد 1.8.0). */
export function ListingSubscriptionCard({ listingId }: { listingId: string }) {
  const query = useListingSubscription(listingId)

  let body
  if (query.isPending) body = <Loading />
  else if (query.isError) body = <ErrorState error={query.error} onRetry={() => void query.refetch()} title="تعذر تحميل الاشتراك" />
  else {
    const s = query.data
    body = (
      <div className="stack">
        {s.auto_expired && <Alert tone="info">أُرشف هذا الإعلان لانتهاء اشتراكه، ويعود منشورًا تلقائيًا عند التجديد.</Alert>}
        <KeyValue
          items={[
            { label: 'الاشتراك', value: <StatusBadge s={s} /> },
            { label: s.active ? 'ينتهي في' : 'انتهى في', value: s.paid_until ? formatDateTime(s.paid_until) : null },
            { label: 'دفعات مؤكدة', value: formatNumber(s.paid_count) },
            { label: 'إلزام الدفع في المنصة', value: s.enforced ? 'مفعل' : 'متوقف' },
          ]}
        />
        {s.payments === null ? (
          <p className="small muted">تفاصيل الدفعات لمن يملك صلاحية «{CAPABILITY_LABELS['payments.read']}».</p>
        ) : s.payments.length > 0 ? (
          <DataTable
            caption="دفعات هذا الإعلان"
            columns={[
              { key: 'created', header: 'التاريخ', render: (p) => <span className="small">{formatDateTime(p.created_at)}</span> },
              { key: 'status', header: 'الحالة', render: (p) => <Badge tone={PAYMENT_STATUS_TONES[p.status]}>{PAYMENT_STATUS_LABELS[p.status]}</Badge> },
              { key: 'amount', header: 'المبلغ', render: (p) => `${formatSar(p.amount_halalas)} / ${formatDays(p.period_days)}` },
              { key: 'paid', header: 'تاريخ الدفع', render: (p) => <span className="small">{formatDateTime(p.paid_at)}</span> },
            ]}
            rows={s.payments}
            rowKey={(p) => p.id}
          />
        ) : null}
      </div>
    )
  }

  return <Card title="اشتراك النشر">{body}</Card>
}
