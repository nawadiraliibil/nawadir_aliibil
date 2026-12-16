import { Button, useNotify } from '@admin/ui'

/** ينسخ الرابط العام للسياسة. */
export function CopyLinkButton({ url, label = 'نسخ الرابط' }: { url: string; label?: string }) {
  const notify = useNotify()
  async function copy() {
    try {
      await navigator.clipboard.writeText(url)
      notify.success('نُسخ الرابط.')
    } catch {
      notify.error('تعذر النسخ؛ انسخ الرابط يدويًا.')
    }
  }
  return (
    <Button
      size="sm"
      variant="ghost"
      onClick={(e) => {
        e.stopPropagation()
        void copy()
      }}
      aria-label={`${label}: ${url}`}
    >
      {label}
    </Button>
  )
}
