import { useCallback, useId, useState } from 'react'
import { useParams } from 'react-router'
import { useAuth } from '@admin/auth/AuthContext'
import { formatDateTime } from '@admin/lib/format'
import { Alert, Badge, Button, Card, ConfirmDialog, EmptyState, ErrorState, KeyValue, Loading, PageHeader, useNotify } from '@admin/ui'
import { usePolicy, useSetArchived } from './api'
import { CopyLinkButton } from './CopyLinkButton'
import { DraftEditor } from './DraftEditor'
import { KIND_LABELS, POLICY_STATUS_LABELS, POLICY_STATUS_TONES, publicUrl, REQUIRED_KINDS } from './logic'
import { POLICY_KINDS, type PolicyDetail, type PolicyKind } from './types'
import { VersionsPanel } from './VersionsPanel'
import './policies.css'

type Tab = 'edit' | 'history'

function isKind(v: string | undefined): v is PolicyKind {
  return v !== undefined && (POLICY_KINDS as readonly string[]).includes(v)
}

function StatusCard({ policy, canPublish }: { policy: PolicyDetail; canPublish: boolean }) {
  const notify = useNotify()
  const archive = useSetArchived()
  const [open, setOpen] = useState(false)
  const required = REQUIRED_KINDS.includes(policy.kind)
  const url = publicUrl(policy.public_path)

  return (
    <Card
      title="الحالة"
      actions={
        canPublish &&
        !required && (
          <Button size="sm" variant={policy.is_archived ? 'secondary' : 'ghost'} onClick={() => setOpen(true)}>
            {policy.is_archived ? 'إلغاء الأرشفة' : 'أرشفة'}
          </Button>
        )
      }
    >
      <KeyValue
        items={[
          {
            label: 'الحالة',
            value: <Badge tone={POLICY_STATUS_TONES[policy.status]}>{POLICY_STATUS_LABELS[policy.status]}</Badge>,
          },
          {
            label: 'الإصدار الساري',
            value: policy.current ? (
              <>
                {policy.current.version}
                {policy.current.is_placeholder && (
                  <>
                    {' '}
                    <Badge tone="warning">نص مؤقت</Badge>
                  </>
                )}
              </>
            ) : (
              'لا يوجد'
            ),
          },
          { label: 'تاريخ السريان', value: policy.current ? formatDateTime(policy.current.effective_at) : null },
          {
            label: 'إصدار مجدول',
            value: policy.scheduled ? `${policy.scheduled.version} — يسري ${formatDateTime(policy.scheduled.effective_at)}` : null,
          },
          {
            label: 'الرابط العام',
            value:
              policy.status === 'PUBLISHED' ? (
                <span className="pol-row-actions">
                  <a className="ltr" href={url} target="_blank" rel="noopener noreferrer">
                    {url}
                  </a>
                  <CopyLinkButton url={url} />
                </span>
              ) : (
                <span className="muted">{url} (لا يعمل قبل النشر)</span>
              ),
            wide: true,
          },
        ]}
      />
      {required && <p className="small muted">سياسة إلزامية لموافقات الحساب أو الدفع: لا تؤرشف.</p>}
      <ConfirmDialog
        open={open}
        title={policy.is_archived ? 'إلغاء أرشفة السياسة' : 'أرشفة السياسة'}
        message={
          policy.is_archived
            ? 'تعود السياسة إلى الموقع والتطبيق بإصدارها الساري.'
            : 'تختفي السياسة من الموقع والتطبيق ويعيد رابطها «غير موجودة»، وتبقى إصداراتها وسجلاتها محفوظة.'
        }
        confirmLabel={policy.is_archived ? 'إلغاء الأرشفة' : 'أرشفة'}
        tone={policy.is_archived ? 'primary' : 'danger'}
        noteLabel="السبب (اختياري)"
        noteMax={500}
        onClose={() => setOpen(false)}
        onConfirm={async (note) => {
          await archive.mutateAsync({ kind: policy.kind, archived: !policy.is_archived, reason: note ?? '' })
          notify.success(policy.is_archived ? 'أُلغيت الأرشفة.' : 'أُرشفت السياسة.')
        }}
      />
    </Card>
  )
}

/** تحرير سياسة واحدة: المسودة والمعاينة والاعتماد، وسجل الإصدارات (المسار policies/:kind). */
export default function PolicyEditorPage() {
  const { kind: raw } = useParams()
  const kind = isKind(raw) ? raw : null
  const { can } = useAuth()
  const canEdit = can('policies.edit')
  const canPublish = can('policies.publish')
  const q = usePolicy(kind)
  const [tab, setTab] = useState<Tab>('edit')
  const [dirty, setDirty] = useState(false)
  const [reloadToken, setReloadToken] = useState(0)
  const baseId = useId()
  const onDirtyChange = useCallback((d: boolean) => setDirty(d), [])
  const onRestored = useCallback(() => {
    setReloadToken((t) => t + 1)
    setTab('edit')
  }, [])

  const crumbs = [{ label: 'السياسات والمستندات القانونية', to: '/admin/policies' }, { label: kind ? KIND_LABELS[kind] : 'غير موجودة' }]

  if (!kind) {
    return (
      <div className="page">
        <PageHeader title="السياسة غير موجودة" crumbs={crumbs} />
        <EmptyState title="لا توجد سياسة بهذا الاسم." />
      </div>
    )
  }
  if (q.isPending) return <Loading />
  if (q.isError)
    return (
      <div className="page">
        <PageHeader title={KIND_LABELS[kind]} crumbs={crumbs} />
        <ErrorState error={q.error} onRetry={() => void q.refetch()} />
      </div>
    )

  const policy = q.data
  const tabs: Array<{ id: Tab; label: string }> = [
    { id: 'edit', label: dirty ? 'المسودة والمعاينة •' : 'المسودة والمعاينة' },
    { id: 'history', label: 'الإصدارات والمقارنة' },
  ]

  return (
    <div className="page">
      <PageHeader
        title={policy.name_ar}
        crumbs={crumbs}
        description="النشر يحدّث الموقع والتطبيق خلال دقيقة دون إصدار جديد للتطبيق. الإصدار المنشور ثابت؛ كل تعديل ينشر إصدارًا جديدًا ويبقى السابق في السجل."
      />
      {policy.is_archived && (
        <Alert tone="warning" title="السياسة مؤرشفة">
          لا تظهر في الموقع ولا التطبيق. ألغِ الأرشفة لإعادتها أو لنشر إصدار جديد.
        </Alert>
      )}
      <StatusCard policy={policy} canPublish={canPublish} />

      <div className="tabs" role="tablist" aria-label="أقسام السياسة">
        {tabs.map((t) => (
          <button
            key={t.id}
            type="button"
            role="tab"
            id={`${baseId}-tab-${t.id}`}
            aria-controls={`${baseId}-panel-${t.id}`}
            aria-selected={tab === t.id}
            tabIndex={tab === t.id ? 0 : -1}
            className="tab"
            onClick={() => setTab(t.id)}
          >
            {t.label}
          </button>
        ))}
      </div>
      {/* المحرر يبقى محملًا عند التبديل كي لا تضيع تعديلاته غير المحفوظة. */}
      <div role="tabpanel" id={`${baseId}-panel-edit`} aria-labelledby={`${baseId}-tab-edit`} hidden={tab !== 'edit'}>
        <DraftEditor policy={policy} canEdit={canEdit} canPublish={canPublish} forceReloadToken={reloadToken} onDirtyChange={onDirtyChange} />
      </div>
      {tab === 'history' && (
        <div role="tabpanel" id={`${baseId}-panel-history`} aria-labelledby={`${baseId}-tab-history`}>
          <VersionsPanel policy={policy} canEdit={canEdit} canPublish={canPublish} editorDirty={dirty} onRestored={onRestored} />
        </div>
      )}
    </div>
  )
}
