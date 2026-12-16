import { useInfiniteQuery, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { rpc } from '@admin/lib/rpc'
import { paymentKeys } from '../payments/api'
import type { PaymentSettings } from '../payments/types'
import type {
  BusinessProfile,
  BusinessProfileValues,
  ConsentFilters,
  ConsentRecord,
  ConsentStats,
  DraftInput,
  PolicyDetail,
  PolicyDraft,
  PolicyKind,
  PolicySummary,
  PolicyVersion,
  PublishInput,
} from './types'

/**
 * طبقة بيانات السياسات عبر دوال العقد 1.10.0 (admin_*_policy*، admin_*_business_profile،
 * admin_set_payment_policy_consent). لا قراءة مباشرة للجداول: الصلاحيات تفحص في الخادم.
 */
export const CONSENTS_PAGE = 50

export const policyKeys = {
  all: ['admin', 'policies'] as const,
  list: ['admin', 'policies', 'list'] as const,
  detail: (kind: PolicyKind) => ['admin', 'policies', 'detail', kind] as const,
  versions: (kind: PolicyKind) => ['admin', 'policies', 'versions', kind] as const,
  version: (id: number) => ['admin', 'policies', 'version', id] as const,
  consentStats: ['admin', 'policies', 'consent-stats'] as const,
  consents: (f: ConsentFilters) => ['admin', 'policies', 'consents', f] as const,
  business: ['admin', 'policies', 'business'] as const,
}

export async function fetchPolicies(): Promise<PolicySummary[]> {
  return ((await rpc('admin_list_policies')) as PolicySummary[] | null) ?? []
}

export async function fetchPolicy(kind: PolicyKind): Promise<PolicyDetail> {
  return (await rpc('admin_get_policy', { p_kind: kind })) as PolicyDetail
}

export async function fetchPolicyVersions(kind: PolicyKind): Promise<PolicyVersion[]> {
  return ((await rpc('admin_list_policy_versions', { p_kind: kind })) as PolicyVersion[] | null) ?? []
}

export async function fetchPolicyVersion(id: number): Promise<PolicyVersion> {
  return (await rpc('admin_get_policy_version', { p_document_id: id })) as PolicyVersion
}

export async function saveDraft(input: DraftInput): Promise<PolicyDraft> {
  return (await rpc('admin_save_policy_draft', {
    p_kind: input.kind,
    p_title: input.title,
    p_content: input.content,
    p_summary: input.summary,
    p_change_summary: input.change_summary,
    p_requires_reconsent: input.requires_reconsent,
    ...(input.expected_lock_version === null ? {} : { p_expected_lock_version: input.expected_lock_version }),
  })) as PolicyDraft
}

export async function discardDraft(kind: PolicyKind, lockVersion: number): Promise<void> {
  await rpc('admin_discard_policy_draft', { p_kind: kind, p_expected_lock_version: lockVersion })
}

export async function restoreVersion(documentId: number, lockVersion: number | null): Promise<PolicyDraft> {
  return (await rpc('admin_restore_policy_version', {
    p_document_id: documentId,
    ...(lockVersion === null ? {} : { p_expected_lock_version: lockVersion }),
  })) as PolicyDraft
}

export async function publishPolicy(input: PublishInput): Promise<PolicyVersion> {
  return (await rpc('admin_publish_policy', {
    p_kind: input.kind,
    p_expected_lock_version: input.expected_lock_version,
    ...(input.effective_at ? { p_effective_at: input.effective_at } : {}),
  })) as PolicyVersion
}

export async function cancelScheduled(documentId: number, reason: string): Promise<PolicyVersion & { returned_to_draft: boolean }> {
  return (await rpc('admin_cancel_scheduled_policy', {
    p_document_id: documentId,
    ...(reason.trim() ? { p_reason: reason.trim() } : {}),
  })) as PolicyVersion & { returned_to_draft: boolean }
}

export async function setArchived(kind: PolicyKind, archived: boolean, reason: string): Promise<PolicySummary> {
  return (await rpc('admin_set_policy_archived', {
    p_kind: kind,
    p_archived: archived,
    ...(reason.trim() ? { p_reason: reason.trim() } : {}),
  })) as PolicySummary
}

export async function fetchConsentStats(): Promise<ConsentStats> {
  return (await rpc('admin_policy_consent_stats')) as ConsentStats
}

export async function fetchConsentsPage(filters: ConsentFilters, beforeId: number | null): Promise<ConsentRecord[]> {
  const args: { p_context?: string; p_user_id?: string; p_limit: number; p_before_id?: number } = { p_limit: CONSENTS_PAGE }
  if (filters.context) args.p_context = filters.context
  const user = filters.user_id.trim()
  if (user) args.p_user_id = user
  if (beforeId !== null) args.p_before_id = beforeId
  return ((await rpc('admin_list_policy_consents', args)) as ConsentRecord[] | null) ?? []
}

export function nextConsentCursor(lastPage: ConsentRecord[]): number | undefined {
  if (lastPage.length < CONSENTS_PAGE) return undefined
  return lastPage[lastPage.length - 1]?.id
}

export async function fetchBusinessProfile(): Promise<BusinessProfile> {
  return (await rpc('admin_get_business_profile')) as BusinessProfile
}

export async function updateBusinessProfile(values: BusinessProfileValues, expectedUpdatedAt: string): Promise<BusinessProfile> {
  return (await rpc('admin_update_business_profile', {
    p_profile: values,
    p_expected_updated_at: expectedUpdatedAt,
  })) as BusinessProfile
}

export async function setPaymentConsent(required: boolean, note: string): Promise<PaymentSettings> {
  return (await rpc('admin_set_payment_policy_consent', {
    p_required: required,
    ...(note.trim() ? { p_note: note.trim() } : {}),
  })) as PaymentSettings
}

// ---------------------------------------------------------------------------
// الخطافات
// ---------------------------------------------------------------------------

export function usePolicies() {
  return useQuery({ queryKey: policyKeys.list, queryFn: fetchPolicies })
}

export function usePolicy(kind: PolicyKind | null) {
  return useQuery({
    queryKey: policyKeys.detail(kind ?? 'TERMS'),
    queryFn: () => fetchPolicy(kind!),
    enabled: kind !== null,
  })
}

export function usePolicyVersions(kind: PolicyKind) {
  return useQuery({ queryKey: policyKeys.versions(kind), queryFn: () => fetchPolicyVersions(kind) })
}

export function usePolicyVersion(id: number | null) {
  return useQuery({
    queryKey: policyKeys.version(id ?? 0),
    queryFn: () => fetchPolicyVersion(id!),
    enabled: id !== null,
    staleTime: Infinity, // الإصدار المنشور لا يتغير (عدا السحب، ويعاد جلبه مع القائمة).
  })
}

export function useConsentStats(enabled: boolean) {
  return useQuery({ queryKey: policyKeys.consentStats, queryFn: fetchConsentStats, enabled })
}

export function useConsents(filters: ConsentFilters, enabled: boolean) {
  return useInfiniteQuery({
    queryKey: policyKeys.consents(filters),
    queryFn: ({ pageParam }) => fetchConsentsPage(filters, pageParam),
    initialPageParam: null as number | null,
    getNextPageParam: (last) => nextConsentCursor(last) ?? null,
    enabled,
  })
}

export function useBusinessProfile() {
  return useQuery({ queryKey: policyKeys.business, queryFn: fetchBusinessProfile })
}

/** كل تغيير يعيد جلب القائمة والتفاصيل والإصدارات (الخادم مصدر الحقيقة). */
function useInvalidatePolicies() {
  const qc = useQueryClient()
  return () => qc.invalidateQueries({ queryKey: policyKeys.all })
}

export function useSaveDraft() {
  const qc = useQueryClient()
  const invalidate = useInvalidatePolicies()
  return useMutation({
    mutationFn: saveDraft,
    onSuccess: (draft) => {
      qc.setQueryData<PolicyDetail>(policyKeys.detail(draft.kind), (old) => (old ? { ...old, draft } : old))
      return invalidate()
    },
  })
}

export function useDiscardDraft() {
  const invalidate = useInvalidatePolicies()
  return useMutation({
    mutationFn: ({ kind, lockVersion }: { kind: PolicyKind; lockVersion: number }) => discardDraft(kind, lockVersion),
    onSuccess: () => invalidate(),
  })
}

export function useRestoreVersion() {
  const invalidate = useInvalidatePolicies()
  return useMutation({
    mutationFn: ({ documentId, lockVersion }: { documentId: number; lockVersion: number | null }) =>
      restoreVersion(documentId, lockVersion),
    onSuccess: () => invalidate(),
  })
}

export function usePublishPolicy() {
  const invalidate = useInvalidatePolicies()
  return useMutation({ mutationFn: publishPolicy, onSuccess: () => invalidate() })
}

export function useCancelScheduled() {
  const invalidate = useInvalidatePolicies()
  return useMutation({
    mutationFn: ({ documentId, reason }: { documentId: number; reason: string }) => cancelScheduled(documentId, reason),
    onSuccess: () => invalidate(),
  })
}

export function useSetArchived() {
  const invalidate = useInvalidatePolicies()
  return useMutation({
    mutationFn: ({ kind, archived, reason }: { kind: PolicyKind; archived: boolean; reason: string }) =>
      setArchived(kind, archived, reason),
    onSuccess: () => invalidate(),
  })
}

export function useUpdateBusinessProfile() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: ({ values, expectedUpdatedAt }: { values: BusinessProfileValues; expectedUpdatedAt: string }) =>
      updateBusinessProfile(values, expectedUpdatedAt),
    onSuccess: (saved) => qc.setQueryData(policyKeys.business, saved),
  })
}

export function useSetPaymentConsent() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: ({ required, note }: { required: boolean; note: string }) => setPaymentConsent(required, note),
    onSuccess: (saved) => {
      qc.setQueryData(paymentKeys.settings, saved)
      void qc.invalidateQueries({ queryKey: paymentKeys.all })
      return qc.invalidateQueries({ queryKey: policyKeys.consentStats })
    },
  })
}
