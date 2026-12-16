// أشكال ردود دوال السياسات (العقد 1.10.0، contracts/api/rpc.yaml، ADMIN-POLICIES-20261216).
// المصدر: private.policy_admin_json وpolicy_version_json وpolicy_draft_json في
// supabase/migrations/20261216174143_policy_management.sql.

export const POLICY_KINDS = ['TERMS', 'PRIVACY', 'PAYMENT_REFUND', 'ADVERTISING', 'COMPLAINTS', 'ACCOUNT_DELETION'] as const
export type PolicyKind = (typeof POLICY_KINDS)[number]

/** حالة السياسة في القائمة: مسودة (لم تنشر قط)، منشورة، مجدولة للنشر، مؤرشفة. */
export type PolicyStatus = 'DRAFT' | 'PUBLISHED' | 'SCHEDULED' | 'ARCHIVED'

/** حالة الإصدار: ساري، سابق، مجدول، مسحوب قبل سريانه. */
export type VersionStatus = 'CURRENT' | 'SUPERSEDED' | 'SCHEDULED' | 'WITHDRAWN'

export interface PolicyVersion {
  id: number
  kind: PolicyKind
  version: number
  title: string
  summary: string | null
  change_summary: string | null
  requires_reconsent: boolean
  is_placeholder: boolean
  status: VersionStatus
  published_at: string
  effective_at: string
  published_by: string | null
  published_by_email: string | null
  restored_from_id: number | null
  withdrawn_at: string | null
  withdrawn_by: string | null
  withdrawn_reason: string | null
  content_length: number
  /** مع الإصدار الكامل فقط (admin_get_policy_version، admin_get_policy). */
  content?: string
  body?: string
  /** PLAIN: إصدار قديم بلا محتوى منسق (يعرض body نصًا عاديًا). */
  content_format?: 'PLAIN' | 'MARKDOWN'
}

export interface PolicyDraft {
  kind: PolicyKind
  title: string
  summary: string | null
  change_summary: string | null
  requires_reconsent: boolean
  based_on_id: number | null
  restored_from_id: number | null
  lock_version: number
  created_at: string
  created_by: string | null
  updated_at: string
  updated_by: string | null
  updated_by_email: string | null
  content_length: number
  unresolved_placeholders: boolean
  content?: string
}

export interface PolicySummary {
  kind: PolicyKind
  slug: string
  name_ar: string
  public_path: string
  sort_order: number
  is_archived: boolean
  archived_at: string | null
  status: PolicyStatus
  current: PolicyVersion | null
  scheduled: PolicyVersion | null
  draft: PolicyDraft | null
  latest_version: number | null
  last_modified_at: string | null
  last_modified_by: string | null
  last_modified_by_email: string | null
}

/** admin_get_policy: الملخص مع المسودة والساري والمجدول كاملة المحتوى. */
export type PolicyDetail = PolicySummary

export interface DraftInput {
  kind: PolicyKind
  title: string
  content: string
  summary: string
  change_summary: string
  requires_reconsent: boolean
  /** null لإنشاء مسودة جديدة. */
  expected_lock_version: number | null
}

export interface PublishInput {
  kind: PolicyKind
  expected_lock_version: number
  /** null = سريان فوري. */
  effective_at: string | null
}

export interface ConsentStatsItem {
  kind: PolicyKind
  document_id: number
  version: number
  account_consent_required: boolean
  baseline_version: number | null
  account_consents_current: number
  users_satisfied: number | null
  payment_acceptances_30d: number
  payment_acceptances_total: number
}

export interface ConsentStats {
  generated_at: string
  profiles_total: number
  require_payment_consent: boolean
  items: ConsentStatsItem[]
}

export type ConsentContext = 'ACCOUNT' | 'PAYMENT'
export type ConsentChannel = 'WEB' | 'ANDROID' | 'IOS'

export interface ConsentRecord {
  id: number
  user_id: string
  user_display_name: string | null
  document_id: number
  kind: PolicyKind
  version: number
  accepted_at: string
  context: ConsentContext
  channel: ConsentChannel | null
  listing_id: string | null
  quoted_amount_halalas: number | null
  quoted_period_days: number | null
}

export interface ConsentFilters {
  context: '' | ConsentContext
  user_id: string
}

export const BUSINESS_FIELDS = [
  'platform_name',
  'legal_name',
  'trade_name',
  'cr_number',
  'unified_number',
  'vat_number',
  'national_address',
  'email',
  'phone',
  'whatsapp',
  'working_hours',
  'website',
] as const
export type BusinessField = (typeof BUSINESS_FIELDS)[number]

export type BusinessProfileValues = Record<BusinessField, string | null>

export interface BusinessProfile extends BusinessProfileValues {
  updated_at: string
  updated_by: string | null
  updated_by_email: string | null
}

/** private.payment_settings_json بعد الترحيل. */
export interface PaymentConsentSettings {
  enforce_payment: boolean
  amount_halalas: number
  currency: 'SAR'
  period_days: number
  require_policy_consent: boolean
  updated_at: string
}
