import { useEffect, useRef } from 'react'

export const UNSAVED_MESSAGE = 'لديك تعديلات غير محفوظة على المسودة. هل تريد المغادرة دون حفظها؟'

/**
 * تحذير قبل مغادرة صفحة فيها تعديلات غير محفوظة: إغلاق التبويب أو تحديثه (beforeunload)،
 * والانتقال بروابط اللوحة (اعتراض النقر قبل أن يعالجه الموجه). الموجه تعريفي (BrowserRouter)
 * فلا يتاح useBlocker؛ زر الرجوع في المتصفح لا يعترض.
 */
export function useUnsavedGuard(dirty: boolean, confirmLeave: (message: string) => boolean = (m) => window.confirm(m)) {
  const dirtyRef = useRef(dirty)
  dirtyRef.current = dirty
  const confirmRef = useRef(confirmLeave)
  confirmRef.current = confirmLeave

  useEffect(() => {
    function onBeforeUnload(e: BeforeUnloadEvent) {
      if (!dirtyRef.current) return
      e.preventDefault()
      e.returnValue = ''
    }
    function onClick(e: MouseEvent) {
      if (!dirtyRef.current || e.defaultPrevented || e.button !== 0) return
      if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return
      const a = (e.target as Element | null)?.closest?.('a[href]')
      if (!a || a.getAttribute('target') === '_blank' || a.hasAttribute('download')) return
      const href = a.getAttribute('href') ?? ''
      if (href.startsWith('#')) return
      if (!confirmRef.current(UNSAVED_MESSAGE)) {
        e.preventDefault()
        e.stopPropagation()
      }
    }
    window.addEventListener('beforeunload', onBeforeUnload)
    document.addEventListener('click', onClick, true)
    return () => {
      window.removeEventListener('beforeunload', onBeforeUnload)
      document.removeEventListener('click', onClick, true)
    }
  }, [])
}
