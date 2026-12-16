import { useEffect, useMemo, useRef, useState, type FormEvent } from 'react'
import { errorMessage, toApiError } from '@admin/lib/errors'
import { formatDateTime, formatNumber } from '@admin/lib/format'
import { Alert, Button, Card, CheckboxField, ConfirmDialog, TextAreaField, TextField, useNotify } from '@admin/ui'
import { hasPlaceholders, MAX_CONTENT_CHARS, policyProblems } from '../../../../landing/lib/policy-markdown.mjs'
import { useDiscardDraft, useSaveDraft } from './api'
import { ACCOUNT_CONSENT_KINDS, applyToolbar, PAYMENT_CONSENT_KINDS, problemLabel, type ToolbarAction } from './logic'
import { PolicyPreview, type PreviewMode } from './PolicyPreview'
import { PublishDialog } from './PublishDialog'
import type { PolicyDetail, PolicyDraft } from './types'
import { useUnsavedGuard } from './useUnsavedGuard'

interface FormValues {
  title: string
  summary: string
  content: string
  change_summary: string
  requires_reconsent: boolean
}

type Errors = Partial<Record<keyof FormValues, string>>

/** مفتاح نسخة الخادم التي حمل منها المحرر: المسودة بقفلها، أو الإصدار الساري. */
function serverKey(p: PolicyDetail): string {
  return p.draft ? `d${p.draft.lock_version}` : `c${(p.scheduled ?? p.current)?.id ?? 0}`
}

function baseValues(p: PolicyDetail): FormValues {
  if (p.draft) {
    return {
      title: p.draft.title,
      summary: p.draft.summary ?? '',
      content: p.draft.content ?? '',
      change_summary: p.draft.change_summary ?? '',
      requires_reconsent: p.draft.requires_reconsent,
    }
  }
  // لا مسودة: يبدأ التحرير من الإصدار المجدول إن وجد، وإلا الساري (أو فارغًا لسياسة لم تنشر قط).
  const c = p.scheduled ?? p.current
  return {
    title: c?.title ?? p.name_ar,
    summary: c?.summary ?? '',
    content: c?.content ?? '',
    change_summary: '',
    requires_reconsent: false,
  }
}

function sameValues(a: FormValues, b: FormValues): boolean {
  return (
    a.title === b.title &&
    a.summary === b.summary &&
    a.content.replace(/\r\n?/g, '\n') === b.content.replace(/\r\n?/g, '\n') &&
    a.change_summary === b.change_summary &&
    a.requires_reconsent === b.requires_reconsent
  )
}

const TOOLS: Array<{ action: ToolbarAction; label: string; text: string }> = [
  { action: 'h2', label: 'عنوان رئيسي', text: 'ع١' },
  { action: 'h3', label: 'عنوان فرعي', text: 'ع٢' },
  { action: 'bold', label: 'نص عريض', text: 'B' },
  { action: 'ul', label: 'قائمة نقطية', text: '•' },
  { action: 'ol', label: 'قائمة مرقمة', text: '١.' },
  { action: 'link', label: 'رابط', text: '🔗' },
  { action: 'placeholder', label: 'علامة استكمال', text: '[[ ]]' },
]

const PREVIEW_LABELS: Record<PreviewMode, string> = { web: 'الموقع', mobile: 'الجوال', plain: 'التطبيق الحالي' }

function reconsentHint(kind: PolicyDetail['kind']): string {
  if (ACCOUNT_CONSENT_KINDS.includes(kind)) {
    return 'يطلب التطبيق من كل مستخدم الموافقة على الإصدار الجديد. لا تفعّله للتعديل الشكلي (إملاء أو تنسيق). أول نص نهائي بعد النص المؤقت يطلب الموافقة دائمًا.'
  }
  if (PAYMENT_CONSENT_KINDS.includes(kind)) {
    return 'موافقة الدفع تطلب على الإصدار الساري قبل كل دفعة على أي حال؛ هذا الخيار يوثق أن التعديل جوهري.'
  }
  return 'يوثق أن التعديل جوهري في سجل الإصدارات؛ لا يطلب التطبيق موافقة على هذه السياسة.'
}

interface DraftEditorProps {
  policy: PolicyDetail
  canEdit: boolean
  canPublish: boolean
  /** يتغير عند إجراء خارجي يستبدل المسودة عمدًا (استعادة إصدار): يعاد تحميل المحرر. */
  forceReloadToken: number
  onDirtyChange: (dirty: boolean) => void
}

/** تحرير مسودة السياسة ومعاينتها وحفظها واعتمادها. */
export function DraftEditor({ policy, canEdit, canPublish, forceReloadToken, onDirtyChange }: DraftEditorProps) {
  const notify = useNotify()
  const save = useSaveDraft()
  const discard = useDiscardDraft()
  const textareaRef = useRef<HTMLTextAreaElement>(null)
  const [loaded, setLoaded] = useState(() => ({ key: serverKey(policy), values: baseValues(policy) }))
  const [form, setForm] = useState<FormValues>(loaded.values)
  const [errors, setErrors] = useState<Errors>({})
  const [serverError, setServerError] = useState<string | null>(null)
  const [stale, setStale] = useState(false)
  const [preview, setPreview] = useState<PreviewMode>('web')
  const [discardOpen, setDiscardOpen] = useState(false)
  const [publishOpen, setPublishOpen] = useState(false)
  const forceRef = useRef(false)
  const tokenRef = useRef(forceReloadToken)

  const dirty = !sameValues(form, loaded.values)
  useUnsavedGuard(dirty && canEdit)
  useEffect(() => onDirtyChange(dirty), [dirty, onDirtyChange])

  if (tokenRef.current !== forceReloadToken) {
    tokenRef.current = forceReloadToken
    forceRef.current = true
  }

  // تغيرت نسخة الخادم: يحمل المحرر الجديدة إن لم تكن فيه تعديلات (أو طلب ذلك صراحة)، وإلا ينبه.
  const key = serverKey(policy)
  useEffect(() => {
    if (key === loaded.key) return
    const next = baseValues(policy)
    if (forceRef.current || sameValues(form, loaded.values) || sameValues(form, next)) {
      forceRef.current = false
      setLoaded({ key, values: next })
      setForm(next)
      setStale(false)
      setErrors({})
    } else {
      setStale(true)
    }
    // form مقصود خارج الاعتماديات: يقيم عند تغير نسخة الخادم فقط.
  }, [key, policy])

  const liveProblems = useMemo(() => (form.content ? policyProblems(form.content) : []), [form.content])
  const placeholders = useMemo(() => hasPlaceholders(form.content) || /\[\[/.test(form.title), [form.content, form.title])

  function set<K extends keyof FormValues>(k: K, v: FormValues[K]) {
    setForm((f) => ({ ...f, [k]: v }))
  }

  function tool(action: ToolbarAction) {
    const el = textareaRef.current
    if (!el) return
    const next = applyToolbar(action, { value: form.content, start: el.selectionStart, end: el.selectionEnd })
    set('content', next.value)
    requestAnimationFrame(() => {
      el.focus()
      el.setSelectionRange(next.start, next.end)
    })
  }

  function reloadFromServer() {
    const next = baseValues(policy)
    setLoaded({ key, values: next })
    setForm(next)
    setStale(false)
    setServerError(null)
    setErrors({})
  }

  async function onSave(e: FormEvent) {
    e.preventDefault()
    const found: Errors = {}
    const title = form.title.trim().replace(/\s+/g, ' ')
    if (title.length < 3 || title.length > 120) found.title = 'العنوان من 3 إلى 120 حرفًا.'
    if (form.summary.trim().length > 300) found.summary = 'الملخص 300 حرف على الأكثر.'
    if (form.change_summary.trim().length > 1000) found.change_summary = 'ملخص التعديلات 1000 حرف على الأكثر.'
    const problems = policyProblems(form.content)
    if (problems.length > 0) found.content = problems.map(problemLabel).join(' ')
    setErrors(found)
    setServerError(null)
    if (Object.keys(found).length > 0) return
    try {
      const saved = await save.mutateAsync({
        kind: policy.kind,
        title,
        content: form.content,
        summary: form.summary,
        change_summary: form.change_summary,
        requires_reconsent: form.requires_reconsent,
        expected_lock_version: policy.draft?.lock_version ?? null,
      })
      const values: FormValues = {
        title: saved.title,
        summary: saved.summary ?? '',
        content: saved.content ?? form.content,
        change_summary: saved.change_summary ?? '',
        requires_reconsent: saved.requires_reconsent,
      }
      setLoaded({ key: `d${saved.lock_version}`, values })
      setForm(values)
      setStale(false)
      notify.success('حُفظت المسودة. لا تظهر للعامة قبل اعتمادها ونشرها.')
    } catch (err) {
      const apiErr = toApiError(err)
      if (apiErr.code === 'VERSION_CHANGED') {
        const by = typeof apiErr.details.updated_by_email === 'string' ? apiErr.details.updated_by_email : 'موظف آخر'
        const at = typeof apiErr.details.updated_at === 'string' ? ` (${formatDateTime(apiErr.details.updated_at)})` : ''
        setServerError(`حفظ ${by} نسخة أحدث من المسودة${at}. نصك ما زال في المحرر: انسخه إن احتجته، ثم حمّل النسخة الأحدث.`)
        setStale(true)
        return
      }
      if (apiErr.code === 'VALIDATION_FAILED') {
        const problems = Array.isArray(apiErr.details.content_problems) ? (apiErr.details.content_problems as string[]) : []
        const map: Errors = {}
        for (const f of apiErr.fields) {
          const k = f.replace(/^p_/, '') as keyof FormValues
          map[k] = k === 'content' && problems.length ? problems.map(problemLabel).join(' ') : 'رفض الخادم هذه القيمة.'
        }
        setErrors(map)
      }
      setServerError(errorMessage(err))
    }
  }

  const savedDraft = policy.draft && policy.draft.content !== undefined ? (policy.draft as PolicyDraft & { content: string }) : null
  const readOnly = !canEdit

  return (
    <div className="pol-editor">
      <form className="stack" onSubmit={(e) => void onSave(e)} noValidate aria-label="مسودة السياسة">
        {stale && (
          <Alert tone="warning" title="تغيرت المسودة في الخادم">
            {serverError ?? 'حفظ موظف آخر نسخة أحدث من المسودة أو نُشرت. تعديلاتك ما زالت في المحرر ولم تحفظ.'}{' '}
            <Button size="sm" variant="secondary" onClick={reloadFromServer}>
              تحميل النسخة الأحدث (تفقد تعديلاتك)
            </Button>
          </Alert>
        )}
        {serverError && !stale && (
          <Alert tone="danger" title="تعذر الحفظ">
            {serverError}
          </Alert>
        )}
        <Card
          title={policy.draft ? 'المسودة' : policy.scheduled ? 'تحرير نسخة جديدة من النص المجدول' : policy.current ? 'تحرير نسخة جديدة من النص الساري' : 'مسودة جديدة'}
          actions={
            policy.draft && (
              <span className="small muted">
                القفل {policy.draft.lock_version} — آخر حفظ {formatDateTime(policy.draft.updated_at)}
                {policy.draft.updated_by_email ? ` — ${policy.draft.updated_by_email}` : ''}
              </span>
            )
          }
        >
          <fieldset className="pol-fieldset" disabled={readOnly || save.isPending}>
            <TextField label="العنوان" required maxLength={120} value={form.title} error={errors.title ?? null} onChange={(e) => set('title', e.target.value)} />
            <TextAreaField
              label="ملخص قصير"
              hint="يظهر في مركز السياسات وأعلى الصفحة. 300 حرف على الأكثر."
              maxLength={300}
              rows={2}
              value={form.summary}
              error={errors.summary ?? null}
              onChange={(e) => set('summary', e.target.value)}
            />
            <div className={errors.content ? 'field field-invalid' : 'field'}>
              <label htmlFor="pol-content">
                النص <span className="req" aria-hidden="true">*</span>
              </label>
              <div className="pol-toolbar" role="toolbar" aria-label="أدوات التنسيق" aria-controls="pol-content">
                {TOOLS.map((t) => (
                  <button key={t.action} type="button" className="pol-tool" title={t.label} aria-label={t.label} onClick={() => tool(t.action)}>
                    <span aria-hidden="true">{t.text}</span>
                  </button>
                ))}
                <span className="pol-toolbar-count small muted" aria-live="polite">
                  {formatNumber(form.content.length)} / {formatNumber(MAX_CONTENT_CHARS)}
                </span>
              </div>
              <textarea
                id="pol-content"
                ref={textareaRef}
                className="pol-textarea"
                dir="rtl"
                rows={22}
                value={form.content}
                aria-describedby="pol-content-help"
                aria-invalid={errors.content ? true : undefined}
                onChange={(e) => set('content', e.target.value)}
              />
              <p id="pol-content-help" className="field-hint">
                «## » عنوان رئيسي، «### » فرعي، «- » قائمة، «1. » قائمة مرقمة، **عريض**، [نص](https://…) رابط. لا HTML. علامات [[...]] تمنع النشر حتى تستكمل.
              </p>
              {errors.content && (
                <p className="field-error" role="alert">
                  {errors.content}
                </p>
              )}
            </div>
            {liveProblems.length > 0 && !errors.content && (
              <Alert tone="warning">{liveProblems.map(problemLabel).join(' ')}</Alert>
            )}
            {placeholders && (
              <Alert tone="info" title="علامات استكمال">
                في النص علامات [[...]] تنتظر بيانات أو قرارًا من المالك. تحفظ المسودة بها، لكن لا تنشر حتى تستبدل.
              </Alert>
            )}
            <TextAreaField
              label="ملخص التعديلات"
              hint="ما الذي تغير عن الإصدار السابق؟ يظهر في سجل الإصدارات وللمستخدم عند طلب الموافقة. إلزامي لنشر إصدار جديد."
              maxLength={1000}
              rows={2}
              value={form.change_summary}
              error={errors.change_summary ?? null}
              onChange={(e) => set('change_summary', e.target.value)}
            />
            <CheckboxField
              label="تعديل جوهري يتطلب موافقة المستخدمين من جديد"
              hint={reconsentHint(policy.kind)}
              checked={form.requires_reconsent}
              onChange={(e) => set('requires_reconsent', e.target.checked)}
            />
          </fieldset>
          {canEdit && (
            <div className="row pol-actions">
              <Button type="submit" variant="primary" loading={save.isPending} disabled={!dirty}>
                حفظ المسودة
              </Button>
              {dirty && (
                <Button variant="ghost" onClick={() => setForm(loaded.values)} disabled={save.isPending}>
                  تراجع عن التعديلات
                </Button>
              )}
              {policy.draft && (
                <Button variant="danger" onClick={() => setDiscardOpen(true)} disabled={save.isPending}>
                  حذف المسودة
                </Button>
              )}
            </div>
          )}
          {readOnly && <p className="small muted">العرض للاطلاع فقط: التحرير لمن يملك صلاحية تحرير السياسات.</p>}
        </Card>

        {canPublish && (
          <Card title="الاعتماد والنشر">
            {!policy.draft ? (
              <p className="small muted">احفظ مسودة أولًا؛ النشر يعتمد المسودة المحفوظة.</p>
            ) : dirty ? (
              <p className="small muted">احفظ التعديلات قبل النشر؛ ينشر الخادم المسودة المحفوظة لا ما في المحرر.</p>
            ) : policy.is_archived ? (
              <p className="small muted">السياسة مؤرشفة؛ ألغِ الأرشفة لنشرها.</p>
            ) : null}
            <Button variant="primary" onClick={() => setPublishOpen(true)} disabled={!savedDraft || dirty || policy.is_archived}>
              اعتماد ونشر…
            </Button>
          </Card>
        )}
      </form>

      <aside className="pol-editor-side" aria-label="المعاينة">
        <Card
          title="المعاينة"
          actions={
            <div className="pol-seg" role="group" aria-label="نوع المعاينة">
              {(Object.keys(PREVIEW_LABELS) as PreviewMode[]).map((m) => (
                <button key={m} type="button" className="pol-seg-btn" aria-pressed={preview === m} onClick={() => setPreview(m)}>
                  {PREVIEW_LABELS[m]}
                </button>
              ))}
            </div>
          }
        >
          <PolicyPreview mode={preview} title={form.title} summary={form.summary} content={form.content} version={null} />
        </Card>
      </aside>

      <ConfirmDialog
        open={discardOpen}
        title="حذف المسودة"
        message="تحذف المسودة وتعديلاتها غير المنشورة. الإصدارات المنشورة لا تتأثر. يسجل الإجراء في سجل الإجراءات."
        confirmLabel="حذف المسودة"
        tone="danger"
        onClose={() => setDiscardOpen(false)}
        onConfirm={async () => {
          if (!policy.draft) return
          forceRef.current = true
          try {
            await discard.mutateAsync({ kind: policy.kind, lockVersion: policy.draft.lock_version })
          } catch (err) {
            forceRef.current = false
            throw err
          }
          notify.success('حُذفت المسودة.')
        }}
      />
      {savedDraft && (
        <PublishDialog open={publishOpen} policy={policy} draft={savedDraft} onClose={() => setPublishOpen(false)} onPublished={() => (forceRef.current = true)} />
      )}
    </div>
  )
}
