import { useEffect, useState, type FormEvent } from 'react'
import { useAuth } from '@admin/auth/AuthContext'
import { errorMessage, toApiError } from '@admin/lib/errors'
import { formatDateTime } from '@admin/lib/format'
import { Alert, Button, Card, ErrorState, Loading, TextField, useNotify } from '@admin/ui'
import { useBusinessProfile, useUpdateBusinessProfile } from './api'
import { BUSINESS_FIELD_HINTS, BUSINESS_FIELD_LABELS, validateBusinessField } from './logic'
import { BUSINESS_FIELDS, type BusinessField, type BusinessProfile, type BusinessProfileValues } from './types'

type FormValues = Record<BusinessField, string>
type Errors = Partial<Record<BusinessField, string>>

function toForm(p: BusinessProfile): FormValues {
  return Object.fromEntries(BUSINESS_FIELDS.map((f) => [f, p[f] ?? ''])) as FormValues
}

function toValues(f: FormValues): BusinessProfileValues {
  return Object.fromEntries(BUSINESS_FIELDS.map((k) => [k, f[k].trim() === '' ? null : f[k].trim()])) as BusinessProfileValues
}

/** الحقول المطلوبة نظامًا قبل التفعيل التجاري (نظام التجارة الإلكترونية وشروط ميسر). */
const REQUIRED_FOR_LAUNCH: readonly BusinessField[] = ['legal_name', 'cr_number', 'national_address', 'email', 'phone']

const LTR_FIELDS: readonly BusinessField[] = ['cr_number', 'unified_number', 'vat_number', 'email', 'phone', 'whatsapp', 'website']

/**
 * بيانات المنشأة المعروضة في الصفحات العامة وصفحة التواصل (الحقل الفارغ لا يظهر).
 * التعديل بقدرة policies.publish؛ يمنع الكتابة فوق تعديل متزامن (updated_at).
 */
export function BusinessProfileTab() {
  const { can } = useAuth()
  const canEdit = can('policies.publish')
  const notify = useNotify()
  const q = useBusinessProfile()
  const save = useUpdateBusinessProfile()
  const [form, setForm] = useState<FormValues | null>(null)
  const [errors, setErrors] = useState<Errors>({})
  const [serverError, setServerError] = useState<string | null>(null)

  useEffect(() => {
    if (q.data && form === null) setForm(toForm(q.data))
  }, [q.data, form])

  if (q.isPending) return <Loading />
  if (q.isError) return <ErrorState error={q.error} onRetry={() => void q.refetch()} />
  if (!form) return <Loading />

  const profile = q.data
  const missing = REQUIRED_FOR_LAUNCH.filter((f) => !profile[f])
  const dirty = BUSINESS_FIELDS.some((f) => (profile[f] ?? '') !== form[f])

  async function onSubmit(e: FormEvent) {
    e.preventDefault()
    if (!form) return
    const found: Errors = {}
    for (const f of BUSINESS_FIELDS) {
      const problem = validateBusinessField(f, form[f])
      if (problem) found[f] = problem
    }
    setErrors(found)
    setServerError(null)
    if (Object.keys(found).length > 0) return
    try {
      const saved = await save.mutateAsync({ values: toValues(form), expectedUpdatedAt: profile.updated_at })
      setForm(toForm(saved))
      notify.success('حُفظت بيانات المنشأة. تظهر في الصفحات العامة خلال دقيقة.')
    } catch (err) {
      const apiErr = toApiError(err)
      if (apiErr.code === 'VERSION_CHANGED') {
        setServerError('عدّل موظف آخر البيانات بعد فتحها. أعد التحميل ثم أدخل تعديلاتك.')
        return
      }
      if (apiErr.code === 'VALIDATION_FAILED') {
        setErrors(Object.fromEntries(apiErr.fields.map((f) => [f, 'رفض الخادم هذه القيمة.'])) as Errors)
      }
      setServerError(errorMessage(err))
    }
  }

  return (
    <Card
      title="بيانات المنشأة"
      actions={<span className="small muted">آخر تحديث: {formatDateTime(profile.updated_at)}{profile.updated_by_email ? ` — ${profile.updated_by_email}` : ''}</span>}
    >
      <Alert tone="info" title="تُدخل من وثائق المنشأة الرسمية فقط">
        تظهر الحقول المعبأة في تذييل صفحات السياسات وصفحة التواصل، وتعرض في التطبيق. لا تدخل قيمة غير معتمدة من مالك المنشأة؛ الحقل الفارغ لا يظهر.
      </Alert>
      {missing.length > 0 && (
        <Alert tone="warning" title="بيانات ناقصة قبل التفعيل التجاري">
          يشترط نظام التجارة الإلكترونية وشروط بوابة الدفع الإفصاح عن: {missing.map((f) => BUSINESS_FIELD_LABELS[f]).join('، ')}.
        </Alert>
      )}
      {serverError && (
        <Alert tone="danger" title="تعذر الحفظ">
          {serverError}{' '}
          {toApiError(save.error).code === 'VERSION_CHANGED' && (
            <Button
              size="sm"
              variant="secondary"
              onClick={() => {
                setServerError(null)
                void q.refetch().then((r) => r.data && setForm(toForm(r.data)))
              }}
            >
              إعادة التحميل
            </Button>
          )}
        </Alert>
      )}
      <form onSubmit={(e) => void onSubmit(e)} noValidate aria-label="بيانات المنشأة">
        <fieldset disabled={!canEdit || save.isPending} className="pol-fieldset">
          <div className="grid grid-2">
            {BUSINESS_FIELDS.map((f) => (
              <TextField
                key={f}
                label={BUSINESS_FIELD_LABELS[f]}
                required={f === 'platform_name'}
                hint={BUSINESS_FIELD_HINTS[f]}
                error={errors[f] ?? null}
                value={form[f]}
                dir={LTR_FIELDS.includes(f) ? 'ltr' : undefined}
                className={LTR_FIELDS.includes(f) ? 'ltr' : undefined}
                maxLength={f === 'national_address' ? 300 : 200}
                onChange={(e) => setForm((x) => (x ? { ...x, [f]: e.target.value } : x))}
              />
            ))}
          </div>
        </fieldset>
        {canEdit ? (
          <div className="row">
            <Button type="submit" variant="primary" loading={save.isPending} disabled={!dirty}>
              حفظ البيانات
            </Button>
            {dirty && (
              <Button
                variant="ghost"
                onClick={() => {
                  setForm(toForm(profile))
                  setErrors({})
                }}
              >
                تراجع عن التعديلات
              </Button>
            )}
          </div>
        ) : (
          <p className="small muted">التعديل لمن يملك صلاحية اعتماد السياسات ونشرها.</p>
        )}
      </form>
    </Card>
  )
}
