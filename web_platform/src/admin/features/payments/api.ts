import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { rpc } from '@admin/lib/rpc'
import type {
  ListingSubscription,
  PaymentCursor,
  PaymentFilters,
  PaymentItem,
  PaymentSettings,
  PaymentSettingsInput,
  PaymentStats,
} from './types'

/**
 * طبقة بيانات المدفوعات عبر دوال العقد 1.8.0 (contracts/api/rpc.yaml، TEAM-DEC-019، INT-012):
 * admin_get_payment_settings وadmin_update_payment_settings وadmin_list_payments
 * وadmin_payment_stats وadmin_get_listing_subscription. لا قراءة مباشرة لجداول الدفع.
 */
export const PAYMENTS_PAGE = 50

export const paymentKeys = {
  all: ['admin', 'payments'] as const,
  settings: ['admin', 'payments', 'settings'] as const,
  stats: ['admin', 'payments', 'stats'] as const,
  lists: ['admin', 'payments', 'list'] as const,
  list: (f: PaymentFilters) => ['admin', 'payments', 'list', f] as const,
  subscription: (listingId: string) => ['admin', 'payments', 'subscription', listingId] as const,
}

export async function fetchPaymentSettings(): Promise<PaymentSettings> {
  return (await rpc('admin_get_payment_settings')) as PaymentSettings
}

export async function updatePaymentSettings(input: PaymentSettingsInput): Promise<PaymentSettings> {
  return (await rpc('admin_update_payment_settings', {
    p_enforce_payment: input.enforce_payment,
    p_amount_halalas: input.amount_halalas,
    p_period_days: input.period_days,
    ...(input.note ? { p_note: input.note } : {}),
  })) as PaymentSettings
}

export async function fetchPaymentStats(): Promise<PaymentStats> {
  return (await rpc('admin_payment_stats')) as PaymentStats
}

export async function fetchPaymentsPage(filters: PaymentFilters, cursor: PaymentCursor | null): Promise<PaymentItem[]> {
  const args: { p_status?: string; p_query?: string; p_limit: number; p_after_created_at?: string; p_after_id?: string } = {
    p_limit: PAYMENTS_PAGE,
  }
  if (filters.status) args.p_status = filters.status
  const q = filters.q.trim()
  if (q) args.p_query = q
  if (cursor) {
    args.p_after_created_at = cursor.created_at
    args.p_after_id = cursor.id
  }
  return ((await rpc('admin_list_payments', args)) as PaymentItem[] | null) ?? []
}

export function nextPaymentCursor(lastPage: PaymentItem[]): PaymentCursor | undefined {
  if (lastPage.length < PAYMENTS_PAGE) return undefined
  const last = lastPage[lastPage.length - 1]
  return last ? { created_at: last.created_at, id: last.id } : undefined
}

export async function fetchListingSubscription(listingId: string): Promise<ListingSubscription> {
  return (await rpc('admin_get_listing_subscription', { p_listing_id: listingId })) as ListingSubscription
}

export function usePaymentSettings() {
  return useQuery({ queryKey: paymentKeys.settings, queryFn: fetchPaymentSettings })
}

export function usePaymentStats(enabled: boolean) {
  return useQuery({ queryKey: paymentKeys.stats, queryFn: fetchPaymentStats, enabled })
}

export function useListingSubscription(listingId: string) {
  return useQuery({
    queryKey: paymentKeys.subscription(listingId),
    queryFn: () => fetchListingSubscription(listingId),
    enabled: Boolean(listingId),
  })
}

export function useUpdatePaymentSettings() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (input: PaymentSettingsInput) => updatePaymentSettings(input),
    onSuccess: (saved) => {
      qc.setQueryData(paymentKeys.settings, saved)
      return qc.invalidateQueries({ queryKey: paymentKeys.all })
    },
  })
}
