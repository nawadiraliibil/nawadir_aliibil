import { useMemo, type MouseEvent } from 'react'
import { formatDate } from '@admin/lib/format'
import { renderPolicyHtml, toPlainText } from '../../../../landing/lib/policy-markdown.mjs'
import { SITE_ORIGIN } from './logic'

export type PreviewMode = 'web' | 'mobile' | 'plain'

interface PolicyPreviewProps {
  mode: PreviewMode
  title: string
  summary?: string | null
  content: string
  version?: number | null
  effectiveAt?: string | null
  publishedAt?: string | null
  /** PLAIN: إصدار قديم نصه عادي (يعرض كما هو). */
  format?: 'PLAIN' | 'MARKDOWN'
}

/** الروابط في المعاينة تفتح في نافذة جديدة كي لا يغادر المحرر صفحته. */
function openLinksInNewTab(e: MouseEvent<HTMLElement>) {
  const a = (e.target as HTMLElement).closest('a')
  if (!a) return
  e.preventDefault()
  const href = a.getAttribute('href')
  if (href) window.open(href, '_blank', 'noopener,noreferrer')
}

/**
 * معاينة النص بالعارض المشترك نفسه للصفحات العامة (landing/lib/policy-markdown.mjs):
 * web كصفحة الموقع بفهرسها، mobile بعرض شاشة الجوال، plain كما تعرضه إصدارات التطبيق
 * السابقة (الحقل body). العارض يهرب كل نص، فلا HTML من المحرر يصل إلى الصفحة.
 */
export function PolicyPreview({ mode, title, summary, content, version, effectiveAt, publishedAt, format = 'MARKDOWN' }: PolicyPreviewProps) {
  const rendered = useMemo(
    () => (format === 'PLAIN' ? null : renderPolicyHtml(content, { internalBase: SITE_ORIGIN })),
    [content, format],
  )
  const plain = useMemo(() => (format === 'PLAIN' ? content : toPlainText(content)), [content, format])

  const meta = (
    <p className="pol-doc-meta">
      {version ? <span>الإصدار {version}</span> : <span>مسودة غير منشورة</span>}
      {effectiveAt && <span>تاريخ السريان: {formatDate(effectiveAt)}</span>}
      {publishedAt && <span>تاريخ النشر: {formatDate(publishedAt)}</span>}
    </p>
  )

  if (mode === 'plain' || !rendered) {
    return (
      <div className="pol-preview pol-preview-plain" aria-label="معاينة النص العادي">
        <p className="small muted">
          هكذا يظهر النص في إصدارات التطبيق السابقة التي تعرض النص العادي (الحقل body): بلا تنسيق، والروابط بين قوسين.
        </p>
        <h3>{title || 'بلا عنوان'}</h3>
        <pre className="pol-plain">{plain}</pre>
      </div>
    )
  }

  const body = (
    <div
      className="pol-doc-body"
      onClick={openLinksInNewTab}
      // العارض يهرب كل نص ويقصر الروابط على https وmailto وtel والمسارات الداخلية.
      dangerouslySetInnerHTML={{ __html: rendered.html }}
    />
  )

  if (mode === 'mobile') {
    return (
      <div className="pol-preview pol-preview-mobile" aria-label="معاينة الجوال">
        <div className="pol-phone">
          <div className="pol-phone-bar">
            <span aria-hidden="true">‹</span>
            <span className="pol-phone-title">{title || 'بلا عنوان'}</span>
          </div>
          <article className="pol-doc pol-doc-mobile">
            {meta}
            {summary && <p className="pol-doc-summary">{summary}</p>}
            {body}
          </article>
        </div>
      </div>
    )
  }

  return (
    <div className="pol-preview pol-preview-web" aria-label="معاينة الموقع">
      <article className="pol-doc">
        <h1 className="pol-doc-title">{title || 'بلا عنوان'}</h1>
        {meta}
        {summary && <p className="pol-doc-summary">{summary}</p>}
        {rendered.toc.length > 1 && (
          <nav className="pol-toc" aria-label="المحتويات">
            <p className="pol-toc-title">المحتويات</p>
            <ol>
              {rendered.toc
                .filter((t) => t.level === 2)
                .map((t) => (
                  <li key={t.id}>{t.text}</li>
                ))}
            </ol>
          </nav>
        )}
        {body}
      </article>
    </div>
  )
}
