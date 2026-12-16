import { useId, useRef, type KeyboardEvent } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router'
import { useAuth } from '@admin/auth/AuthContext'
import { formatDate, formatDateTime } from '@admin/lib/format'
import { Alert, Badge, Card, DataTable, ErrorState, Loading, PageHeader, type Column } from '@admin/ui'
import { usePolicies } from './api'
import { BusinessProfileTab } from './BusinessProfileTab'
import { ConsentsTab } from './ConsentsTab'
import { CopyLinkButton } from './CopyLinkButton'
import { POLICY_STATUS_LABELS, POLICY_STATUS_TONES, publicUrl } from './logic'
import type { PolicySummary } from './types'
import './policies.css'

type Tab = 'list' | 'consents' | 'business'
const TAB_LABELS: Record<Tab, string> = {
  list: 'السياسات',
  consents: 'الموافقات',
  business: 'بيانات المنشأة',
}

function StatusCell({ p }: { p: PolicySummary }) {
  return (
    <span className="pol-badges">
      <Badge tone={POLICY_STATUS_TONES[p.status]}>{POLICY_STATUS_LABELS[p.status]}</Badge>
      {p.status !== 'SCHEDULED' && p.scheduled && (
        <Badge tone="info" title={`يسري ${formatDateTime(p.scheduled.effective_at)}`}>
          إصدار مجدول
        </Badge>
      )}
      {p.status !== 'DRAFT' && p.draft && <Badge tone="gold">مسودة تعديل</Badge>}
      {p.current?.is_placeholder && (
        <Badge tone="warning" title="النص الساري مؤقت حتى يعتمد المالك النص النهائي">
          نص مؤقت
        </Badge>
      )}
      {p.draft?.unresolved_placeholders && (
        <Badge tone="warning" title="في المسودة علامات [[...]] يلزم استكمالها قبل النشر">
          يحتاج استكمالًا
        </Badge>
      )}
    </span>
  )
}

function PoliciesTable() {
  const navigate = useNavigate()
  const q = usePolicies()
  if (q.isPending) return <Loading />
  if (q.isError) return <ErrorState error={q.error} onRetry={() => void q.refetch()} />

  const columns: Column<PolicySummary>[] = [
    {
      key: 'name',
      header: 'السياسة',
      render: (p) => (
        <Link to={`/admin/policies/${p.kind}`} onClick={(e) => e.stopPropagation()}>
          {p.name_ar}
        </Link>
      ),
    },
    { key: 'status', header: 'الحالة', render: (p) => <StatusCell p={p} /> },
    {
      key: 'version',
      header: 'الإصدار',
      className: 'cell-num',
      render: (p) => (p.current ? p.current.version : p.scheduled ? `${p.scheduled.version} (مجدول)` : '—'),
    },
    {
      key: 'effective',
      header: 'تاريخ السريان',
      render: (p) => formatDate(p.current?.effective_at ?? p.scheduled?.effective_at ?? null),
    },
    { key: 'published', header: 'تاريخ النشر', render: (p) => formatDate(p.current?.published_at ?? null) },
    {
      key: 'modified',
      header: 'آخر تعديل',
      render: (p) => (
        <span className="small">
          {formatDateTime(p.last_modified_at)}
          {p.last_modified_by_email && <span className="muted pol-sub ltr">{p.last_modified_by_email}</span>}
          {!p.last_modified_by_email && p.last_modified_at && <span className="muted pol-sub">النظام</span>}
        </span>
      ),
    },
    {
      key: 'link',
      header: 'الرابط العام',
      render: (p) =>
        p.status === 'PUBLISHED' ? (
          <a className="ltr small" href={publicUrl(p.public_path)} target="_blank" rel="noopener noreferrer" onClick={(e) => e.stopPropagation()}>
            {p.public_path}
          </a>
        ) : (
          <span className="small muted">غير منشورة</span>
        ),
    },
    {
      key: 'actions',
      header: <span className="sr-only">إجراءات</span>,
      className: 'cell-actions',
      render: (p) => (
        <span className="pol-row-actions">
          <Link className="btn btn-secondary btn-sm" to={`/admin/policies/${p.kind}`} onClick={(e) => e.stopPropagation()}>
            فتح
          </Link>
          {p.status === 'PUBLISHED' && <CopyLinkButton url={publicUrl(p.public_path)} />}
        </span>
      ),
    },
  ]

  return (
    <Card title="السياسات والمستندات">
      <DataTable
        columns={columns}
        rows={q.data}
        rowKey={(p) => p.kind}
        caption="السياسات القانونية والتجارية"
        onRowClick={(p) => navigate(`/admin/policies/${p.kind}`)}
      />
    </Card>
  )
}

/**
 * السياسات والمستندات القانونية (ADMIN-POLICIES-20261216، العقد 1.10.0): قائمة السياسات الست
 * بحالاتها وإصداراتها، وسجل الموافقات، وبيانات المنشأة المعروضة في الصفحات العامة.
 * القدرات: policies.view للاطلاع، policies.edit للتحرير، policies.publish للاعتماد والنشر،
 * policies.consents.read للموافقات. الخادم يفحص كل استدعاء.
 */
export default function PoliciesPage() {
  const { can } = useAuth()
  const canConsents = can('policies.consents.read')
  const canPolicies = can(['policies.view', 'policies.edit', 'policies.publish'])
  const tabs: Tab[] = [...(canPolicies ? (['list'] as Tab[]) : []), ...(canConsents ? (['consents'] as Tab[]) : []), ...(canPolicies ? (['business'] as Tab[]) : [])]
  const [params, setParams] = useSearchParams()
  const raw = params.get('tab') as Tab | null
  const tab: Tab = raw && tabs.includes(raw) ? raw : (tabs[0] ?? 'list')
  const baseId = useId()
  const refs = useRef<Partial<Record<Tab, HTMLButtonElement | null>>>({})

  function select(next: Tab, focus = false) {
    setParams(
      (prev) => {
        const p = new URLSearchParams(prev)
        p.set('tab', next)
        return p
      },
      { replace: true },
    )
    if (focus) refs.current[next]?.focus()
  }

  function onKeyDown(e: KeyboardEvent<HTMLDivElement>) {
    const i = tabs.indexOf(tab)
    let next: number | null = null
    if (e.key === 'ArrowLeft') next = (i + 1) % tabs.length
    else if (e.key === 'ArrowRight') next = (i - 1 + tabs.length) % tabs.length
    else if (e.key === 'Home') next = 0
    else if (e.key === 'End') next = tabs.length - 1
    if (next === null) return
    e.preventDefault()
    const t = tabs[next]
    if (t) select(t, true)
  }

  return (
    <div className="page">
      <PageHeader
        title="السياسات والمستندات القانونية"
        description="مصدر واحد لنصوص الشروط والخصوصية والدفع والاسترداد والإعلانات والدعم وحذف الحساب. النشر يحدّث الموقع والتطبيق فورًا دون إصدار جديد، ولكل نشر إصدار ثابت لا يعدل بأثر رجعي."
      />
      <Alert tone="warning" title="النصوص مسودات للمراجعة">
        النصوص المقترحة مسودات تحتاج مراجعة قانونية واعتماد مالك المنشأة قبل نشرها. علامات [[...]] تمنع النشر حتى تستكمل ببيانات صحيحة.
      </Alert>
      {tabs.length > 1 && (
        <div className="tabs" role="tablist" aria-label="أقسام السياسات" onKeyDown={onKeyDown}>
          {tabs.map((t) => (
            <button
              key={t}
              ref={(el) => {
                refs.current[t] = el
              }}
              type="button"
              role="tab"
              id={`${baseId}-tab-${t}`}
              aria-controls={`${baseId}-panel-${t}`}
              aria-selected={tab === t}
              tabIndex={tab === t ? 0 : -1}
              className="tab"
              onClick={() => select(t)}
            >
              {TAB_LABELS[t]}
            </button>
          ))}
        </div>
      )}
      <div role="tabpanel" id={`${baseId}-panel-${tab}`} aria-labelledby={`${baseId}-tab-${tab}`} className="stack">
        {tab === 'list' && <PoliciesTable />}
        {tab === 'consents' && <ConsentsTab />}
        {tab === 'business' && <BusinessProfileTab />}
      </div>
    </div>
  )
}
