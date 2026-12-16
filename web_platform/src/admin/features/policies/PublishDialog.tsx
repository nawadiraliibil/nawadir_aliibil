import { useEffect, useMemo, useState } from 'react'
import { errorMessage, toApiError } from '@admin/lib/errors'
import { formatDateTime } from '@admin/lib/format'
import { Alert, Button, CheckboxField, Dialog, TextField, useNotify } from '@admin/ui'
import { policyProblems } from '../../../../landing/lib/policy-markdown.mjs'
import { usePublishPolicy } from './api'
import { checkPublish, problemLabel, riyadhLocalInputToIso, toRiyadhLocalInput, KIND_LABELS } from './logic'
import type { PolicyDetail, PolicyDraft } from './types'

interface PublishDialogProps {
  open: boolean
  policy: PolicyDetail
  /** المسودة المحفوظة بمحتواها (ينشر الخادم المحفوظ لا ما في المحرر). */
  draft: PolicyDraft & { content: string }
  onClose: () => void
  onPublished: () => void
}

const REASON_TEXT: Record<string, string> = {
  archived: 'السياسة مؤرشفة؛ ألغِ الأرشفة أولًا.',
  no_draft: 'لا توجد مسودة محفوظة.',
  scheduled_exists: 'يوجد إصدار مجدول؛ ألغِ جدولته أولًا.',
  change_summary_required: 'ملخص التعديلات إلزامي عند نشر إصدار جديد.',
}

/** اعتماد المسودة المحفوظة ونشرها فورًا أو جدولتها، بعد عرض الموانع والتحذيرات وتأكيد الناشر. */
export function PublishDialog({ open, policy, draft, onClose, onPublished }: PublishDialogProps) {
  const notify = useNotify()
  const publish = usePublishPolicy()
  const [mode, setMode] = useState<'now' | 'schedule'>('now')
  const [when, setWhen] = useState('')
  const [confirmed, setConfirmed] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [now, setNow] = useState(() => new Date())

  useEffect(() => {
    if (!open) return
    const t = new Date()
    setNow(t)
    setMode('now')
    // اقتراح: بعد 7 أيام عند الساعة نفسها (مهلة الإشعار بالتعديل الجوهري).
    setWhen(toRiyadhLocalInput(new Date(t.getTime() + 7 * 24 * 60 * 60 * 1000)))
    setConfirmed(false)
    setError(null)
  }, [open])

  const effectiveAt = mode === 'schedule' ? riyadhLocalInputToIso(when) : null
  // كالخادم: إصدار غير مسحوب (الساري أو المجدول؛ الأقدم منهما يسبقه الساري دائمًا).
  const hasPrevious = Boolean(policy.current || policy.scheduled)
  const check = useMemo(
    () =>
      checkPublish({
        kind: policy.kind,
        hasPrevious,
        currentIsPlaceholder: Boolean(policy.current?.is_placeholder),
        requiresReconsent: draft.requires_reconsent,
        changeSummary: draft.change_summary ?? '',
        content: draft.content,
        title: draft.title,
        effectiveAt,
        now,
        scheduleRequested: mode === 'schedule',
        hasScheduled: Boolean(policy.scheduled),
        contentProblems: policyProblems(draft.content, { publish: true }),
      }),
    [policy, draft, effectiveAt, now, mode, hasPrevious],
  )
  const nextVersion = (policy.latest_version ?? 0) + 1

  async function submit() {
    if (check.blockers.length > 0 || !confirmed) return
    setError(null)
    try {
      const doc = await publish.mutateAsync({ kind: policy.kind, expected_lock_version: draft.lock_version, effective_at: effectiveAt })
      notify.success(
        doc.status === 'SCHEDULED'
          ? `جُدول الإصدار ${doc.version} ليسري ${formatDateTime(doc.effective_at)}.`
          : `نُشر الإصدار ${doc.version}. يظهر في الموقع والتطبيق خلال دقيقة.`,
      )
      onPublished()
      onClose()
    } catch (err) {
      const e = toApiError(err)
      const reason = typeof e.details.reason === 'string' ? e.details.reason : null
      const problems = Array.isArray(e.details.content_problems) ? (e.details.content_problems as string[]) : []
      if (e.code === 'VERSION_CHANGED') setError('عدّل موظف آخر المسودة بعد فتحها. أغلق النافذة وأعد تحميل الصفحة.')
      else if (reason && REASON_TEXT[reason]) setError(REASON_TEXT[reason]!)
      else if (problems.length > 0) setError(problems.map(problemLabel).join(' '))
      else setError(errorMessage(err))
    }
  }

  return (
    <Dialog
      open={open}
      title={`اعتماد ${KIND_LABELS[policy.kind]} ونشرها`}
      onClose={onClose}
      busy={publish.isPending}
      size="lg"
      footer={
        <>
          <Button variant="ghost" onClick={onClose} disabled={publish.isPending}>
            إلغاء
          </Button>
          <Button variant="primary" onClick={() => void submit()} loading={publish.isPending} disabled={check.blockers.length > 0 || !confirmed}>
            {mode === 'schedule' ? `جدولة الإصدار ${nextVersion}` : `نشر الإصدار ${nextVersion}`}
          </Button>
        </>
      }
    >
      <div className="stack">
        <p>
          سيُنشأ الإصدار <strong>{nextVersion}</strong> بعنوان «{draft.title}» من المسودة المحفوظة (القفل {draft.lock_version}). الإصدار المنشور لا يعدل
          بعد ذلك؛ أي تعديل لاحق ينشر إصدارًا جديدًا.
        </p>
        {draft.change_summary && (
          <p className="small">
            <strong>ملخص التعديلات:</strong> {draft.change_summary}
          </p>
        )}

        <fieldset className="pol-fieldset">
          <legend>تاريخ السريان</legend>
          <div className="row">
            <label className="pol-radio">
              <input type="radio" name="pol-when" checked={mode === 'now'} onChange={() => setMode('now')} /> فوري
            </label>
            <label className="pol-radio">
              <input type="radio" name="pol-when" checked={mode === 'schedule'} onChange={() => setMode('schedule')} /> مجدول
            </label>
          </div>
          {mode === 'schedule' && (
            <TextField
              label="يسري في (بتوقيت الرياض)"
              type="datetime-local"
              value={when}
              min={toRiyadhLocalInput(now)}
              onChange={(e) => setWhen(e.target.value)}
              hint="يبقى الإصدار الحالي ساريًا حتى هذا الوقت، ويمكن إلغاء الجدولة قبله."
            />
          )}
        </fieldset>

        {check.blockers.length > 0 && (
          <Alert tone="danger" title="لا يمكن النشر بعد">
            <ul className="pol-list">
              {check.blockers.map((b) => (
                <li key={b}>{b}</li>
              ))}
            </ul>
          </Alert>
        )}
        {check.warnings.length > 0 && (
          <Alert tone="warning" title="قبل النشر">
            <ul className="pol-list">
              {check.warnings.map((w) => (
                <li key={w}>{w}</li>
              ))}
            </ul>
          </Alert>
        )}
        {error && (
          <Alert tone="danger" title="تعذر النشر">
            {error}
          </Alert>
        )}
        <CheckboxField
          label="راجعت النص كاملًا، وأؤكد أن مالك المنشأة اعتمده للنشر."
          checked={confirmed}
          onChange={(e) => setConfirmed(e.target.checked)}
        />
      </div>
    </Dialog>
  )
}
