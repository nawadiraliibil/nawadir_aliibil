// أشكال ردود دوال الدفع الإدارية في العقد 1.8.0 (contracts/schemas/payment-*.schema.json،
// listing-subscription-admin). المبالغ بالهللات (100 = ريال)، والأوقات ISO.

export type PaymentStatus = 'INITIATED' | 'PAID'

/** رد admin_get_payment_settings وadmin_update_payment_settings. */
export interface PaymentSettings {
  enforce_payment: boolean
  amount_halalas: number
  currency: 'SAR'
  period_days: number
  /** العقد 1.10.0: إلزام الموافقة على الشروط وسياسة الدفع قبل الدفع (يدار من قسم السياسات). */
  require_policy_consent?: boolean
  updated_at: string
}

/** عنصر في رد admin_list_payments. */
export interface PaymentItem {
  id: string
  status: PaymentStatus
  amount_halalas: number
  currency: 'SAR'
  period_days: number
  created_at: string
  paid_at: string | null
  moyasar_invoice_id: string | null
  moyasar_payment_id: string | null
  listing_id: string
  public_ref: string | null
  listing_status: string
  listing_deleted: boolean
  title: string | null
  owner_id: string
  owner_display_name: string | null
}

/** رد admin_payment_stats. */
export interface PaymentStats {
  as_of: string
  month_start: string
  settings: PaymentSettings
  revenue: {
    month_halalas: number
    month_count: number
    last_30d_halalas: number
    total_halalas: number
    total_count: number
  }
  /** آخر ستة أشهر بتوقيت الرياض، الأقدم أولًا. */
  monthly: Array<{ month: string; amount_halalas: number; count: number }>
  subscriptions: {
    active: number
    expiring_7d: number
    /** منشور انتهى اشتراكه ولم تؤرشفه المهمة الدورية بعد. */
    overdue_published: number
    auto_expired: number
  }
  published_without_subscription: number
  initiated_24h: number
}

export interface SubscriptionPayment {
  id: string
  status: PaymentStatus
  amount_halalas: number
  currency: 'SAR'
  period_days: number
  created_at: string
  paid_at: string | null
}

/** رد admin_get_listing_subscription؛ payments لمن يملك payments.read وإلا null. */
export interface ListingSubscription {
  listing_id: string
  enforced: boolean
  paid_until: string | null
  active: boolean
  auto_expired: boolean
  updated_at: string | null
  paid_count: number
  payments: SubscriptionPayment[] | null
}

export interface PaymentFilters {
  status: '' | PaymentStatus
  q: string
}

export interface PaymentCursor {
  created_at: string
  id: string
}

export interface PaymentSettingsInput {
  enforce_payment: boolean
  amount_halalas: number
  period_days: number
  note?: string
}
