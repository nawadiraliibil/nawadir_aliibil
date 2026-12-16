import { useMemo, useState } from 'react'
import { formatDateTime } from '@admin/lib/format'
import {
  Alert,
  Badge,
  Button,
  Card,
  ConfirmDialog,
  DataTable,
  Dialog,
  EmptyState,
  ErrorState,
  Loading,
  SelectField,
  useNotify,
  type Column,
} from '@admin/ui'
import { useCancelScheduled, usePolicyVersion, usePolicyVersions, useRestoreVersion } from './api'
import { diffLines, diffStats, VERSION_STATUS_LABELS, VERSION_STATUS_TONES } from './logic'
import { PolicyPreview, type PreviewMode } from './PolicyPreview'
import type { PolicyDetail, PolicyVersion } from './types'

const DRAFT = 'draft'

function VersionViewer({ id, onClose }: { id: number | null; onClose: () => void }) {
  const q = usePolicyVersion(id)
  const [mode, setMode] = useState<PreviewMode>('web')
  const v = q.data
  return (
    <Dialog open={id !== null} title={v ? `الإصدار ${v.version}: ${v.title}` : 'الإصدار'} onClose={onClose} size="lg">
      {q.isPending ? (
        <Loading />
      ) : q.isError ? (
        <ErrorState error={q.error} onRetry={() => void q.refetch()} />
      ) : v ? (
        <div className="stack">
          <div className="pol-seg" role="group" aria-label="نوع المعاينة">
            {(['web', 'mobile', 'plain'] as PreviewMode[]).map((m) => (
              <button key={m} type="button" className="pol-seg-btn" aria-pressed={mode === m} onClick={() => setMode(m)}>
                {m === 'web' ? 'الموقع' : m === 'mobile' ? 'الجوال' : 'النص العادي'}
              </button>
            ))}
          </div>
          <PolicyPreview
            mode={mode}
            title={v.title}
            summary={v.summary}
            content={v.content ?? v.body ?? ''}
            format={v.content_format}
            version={v.version}
            effectiveAt={v.effective_at}
            publishedAt={v.published_at}
          />
        </div>
      ) : null}
    </Dialog>
  )
}

function useComparable(value: string, policy: PolicyDetail): { text: string | null; label: string; pending: boolean } {
  const id = value && value !== DRAFT ? Number(value) : null
  const q = usePolicyVersion(id)
  if (value === DRAFT) return { text: policy.draft?.content ?? null, label: 'المسودة المحفوظة', pending: false }
  if (id === null) return { text: null, label: '', pending: false }
  return { text: q.data ? (q.data.content ?? q.data.body ?? '') : null, label: q.data ? `الإصدار ${q.data.version}` : '', pending: q.isPending }
}

function CompareCard({ policy, versions }: { policy: PolicyDetail; versions: PolicyVersion[] }) {
  const options = [...(policy.draft ? [{ value: DRAFT, label: 'المسودة المحفوظة' }] : []), ...versions.map((v) => ({ value: String(v.id), label: `الإصدار ${v.version} — ${VERSION_STATUS_LABELS[v.status]}` }))]
  const [to, setTo] = useState(options[0]?.value ?? '')
  const [from, setFrom] = useState(options[1]?.value ?? '')
  const a = useComparable(from, policy)
  const b = useComparable(to, policy)
  const ops = useMemo(() => (a.text !== null && b.text !== null ? diffLines(a.text, b.text) : null), [a.text, b.text])
  const stats = ops ? diffStats(ops) : null

  if (options.length < 2) return null
  return (
    <Card title="مقارنة نصين">
      <div className="filters">
        <SelectField label="من (الأقدم)" value={from} onChange={(e) => setFrom(e.target.value)}>
          {options.map((o) => (
            <option key={o.value} value={o.value}>
              {o.label}
            </option>
          ))}
        </SelectField>
        <SelectField label="إلى (الأحدث)" value={to} onChange={(e) => setTo(e.target.value)}>
          {options.map((o) => (
            <option key={o.value} value={o.value}>
              {o.label}
            </option>
          ))}
        </SelectField>
      </div>
      {a.pending || b.pending ? (
        <Loading />
      ) : ops && stats ? (
        <>
          <p className="small muted" aria-live="polite">
            من {a.label} إلى {b.label}: {stats.added} سطرًا مضافًا أو معدلًا، و{stats.removed} محذوفًا أو معدلًا.
          </p>
          <div className="pol-diff" role="table" aria-label="الفروق سطرًا بسطر">
            {ops.map((op, i) => (
              <div key={i} role="row" className={`pol-diff-line pol-diff-${op.type}`}>
                <span role="cell" className="pol-diff-sign" aria-label={op.type === 'add' ? 'مضاف' : op.type === 'del' ? 'محذوف' : 'دون تغيير'}>
                  {op.type === 'add' ? '+' : op.type === 'del' ? '−' : ' '}
                </span>
                <span role="cell">{op.text || ' '}</span>
              </div>
            ))}
          </div>
        </>
      ) : null}
    </Card>
  )
}

interface VersionsPanelProps {
  policy: PolicyDetail
  canEdit: boolean
  canPublish: boolean
  editorDirty: boolean
  onRestored: () => void
}

/** سجل الإصدارات (لا يعدل منشور بأثر رجعي): العرض والمقارنة والاستعادة إلى المسودة وإلغاء الجدولة. */
export function VersionsPanel({ policy, canEdit, canPublish, editorDirty, onRestored }: VersionsPanelProps) {
  const notify = useNotify()
  const q = usePolicyVersions(policy.kind)
  const restore = useRestoreVersion()
  const cancel = useCancelScheduled()
  const [viewing, setViewing] = useState<number | null>(null)
  const [restoring, setRestoring] = useState<PolicyVersion | null>(null)
  const [cancelling, setCancelling] = useState<PolicyVersion | null>(null)

  if (q.isPending) return <Loading />
  if (q.isError) return <ErrorState error={q.error} onRetry={() => void q.refetch()} />

  const columns: Column<PolicyVersion>[] = [
    { key: 'v', header: 'الإصدار', className: 'cell-num', render: (v) => v.version },
    {
      key: 'title',
      header: 'العنوان',
      render: (v) => (
        <span>
          {v.title}
          {v.is_placeholder && (
            <>
              {' '}
              <Badge tone="warning">نص مؤقت</Badge>
            </>
          )}
          {v.restored_from_id && <span className="small muted pol-sub">مستعاد من إصدار سابق</span>}
        </span>
      ),
    },
    {
      key: 'status',
      header: 'الحالة',
      render: (v) => (
        <span className="pol-badges">
          <Badge tone={VERSION_STATUS_TONES[v.status]}>{VERSION_STATUS_LABELS[v.status]}</Badge>
          {v.requires_reconsent && <Badge tone="gold">يطلب الموافقة</Badge>}
        </span>
      ),
    },
    { key: 'effective', header: 'السريان', render: (v) => <span className="small">{formatDateTime(v.effective_at)}</span> },
    {
      key: 'by',
      header: 'النشر',
      render: (v) => (
        <span className="small">
          {formatDateTime(v.published_at)}
          <span className="muted pol-sub ltr">{v.published_by_email ?? 'النظام'}</span>
        </span>
      ),
    },
    {
      key: 'change',
      header: 'ملخص التعديلات',
      render: (v) => (
        <span className="small">
          {v.change_summary ?? <span className="muted">—</span>}
          {v.withdrawn_at && (
            <span className="pol-sub">
              سُحب {formatDateTime(v.withdrawn_at)}
              {v.withdrawn_reason ? `: ${v.withdrawn_reason}` : ''}
            </span>
          )}
        </span>
      ),
    },
    {
      key: 'actions',
      header: <span className="sr-only">إجراءات</span>,
      className: 'cell-actions',
      render: (v) => (
        <span className="pol-row-actions">
          <Button size="sm" variant="secondary" onClick={() => setViewing(v.id)}>
            عرض
          </Button>
          {canEdit && v.content_length > 0 && (
            <Button size="sm" variant="ghost" onClick={() => setRestoring(v)}>
              استعادة إلى المسودة
            </Button>
          )}
          {canPublish && v.status === 'SCHEDULED' && (
            <Button size="sm" variant="danger" onClick={() => setCancelling(v)}>
              إلغاء الجدولة
            </Button>
          )}
        </span>
      ),
    },
  ]

  return (
    <div className="stack">
      <Card title="الإصدارات">
        <p className="small muted">كل نشر ينشئ إصدارًا ثابتًا لا يعدل ولا يحذف؛ الاستعادة تنسخ نص إصدار سابق إلى المسودة لينشر إصدارًا جديدًا.</p>
        <DataTable columns={columns} rows={q.data} rowKey={(v) => String(v.id)} caption="إصدارات السياسة" empty={<EmptyState title="لم ينشر أي إصدار بعد." />} />
      </Card>
      <CompareCard key={`${q.data.length}-${policy.draft?.lock_version ?? 0}`} policy={policy} versions={q.data} />

      <VersionViewer id={viewing} onClose={() => setViewing(null)} />
      <ConfirmDialog
        open={restoring !== null}
        title={restoring ? `استعادة نص الإصدار ${restoring.version}` : 'استعادة'}
        message={
          <>
            <p>ينسخ نص الإصدار إلى المسودة لتراجعه ثم تنشره إصدارًا جديدًا. لا يتغير أي إصدار منشور.</p>
            {policy.draft && <Alert tone="warning">تستبدل المسودة الحالية (القفل {policy.draft.lock_version}) بالنص المستعاد.</Alert>}
            {editorDirty && <Alert tone="danger">في المحرر تعديلات غير محفوظة ستفقد.</Alert>}
          </>
        }
        confirmLabel="استعادة إلى المسودة"
        onClose={() => setRestoring(null)}
        onConfirm={async () => {
          if (!restoring) return
          await restore.mutateAsync({ documentId: restoring.id, lockVersion: policy.draft?.lock_version ?? null })
          onRestored()
          notify.success(`نُسخ نص الإصدار ${restoring.version} إلى المسودة.`)
        }}
      />
      <ConfirmDialog
        open={cancelling !== null}
        title={cancelling ? `إلغاء جدولة الإصدار ${cancelling.version}` : 'إلغاء الجدولة'}
        message={
          <>
            <p>يُسحب الإصدار قبل سريانه ويبقى في السجل مسحوبًا، ويبقى الإصدار الحالي ساريًا.</p>
            {!policy.draft && <p>يعاد نصه إلى المسودة لتعدله وتنشره من جديد.</p>}
          </>
        }
        confirmLabel="إلغاء الجدولة"
        tone="danger"
        noteLabel="السبب (اختياري)"
        noteMax={500}
        onClose={() => setCancelling(null)}
        onConfirm={async (note) => {
          if (!cancelling) return
          const res = await cancel.mutateAsync({ documentId: cancelling.id, reason: note ?? '' })
          if (res.returned_to_draft) onRestored()
          notify.success(res.returned_to_draft ? 'أُلغيت الجدولة وأعيد النص إلى المسودة.' : 'أُلغيت الجدولة.')
        }}
      />
    </div>
  )
}
