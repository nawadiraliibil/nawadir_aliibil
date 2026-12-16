// يكتب contracts/schemas (JSON Schema 2020-12) — MOBILE-CON-101
// القيم المغلقة (enums ورموز الأخطاء) تقرأ من api/enums.json وapi/errors.json.
// التشغيل من جذر المستودع: node contracts/tools/build_schemas.mjs
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";

const enums = JSON.parse(readFileSync("contracts/api/enums.json", "utf8"));
const errors = JSON.parse(readFileSync("contracts/api/errors.json", "utf8"));

const BASE = "https://nawadiraliibil.example/contracts/schemas";
const str = { type: "string" };
const int = { type: "integer" };
const bool = { type: "boolean" };
const uuid = { type: "string", format: "uuid" };
const time = { type: "string", format: "date-time" };
const nullable = (schema) => ({ anyOf: [schema, { type: "null" }] });
const en = (name) => ({ enum: enums[name] });
const object = (properties, optional = []) => ({
  type: "object",
  additionalProperties: false,
  required: Object.keys(properties).filter((k) => !optional.includes(k)),
  properties,
});
const positive = { type: "integer", minimum: 1 };
const halalas = { type: "integer", minimum: 0, description: "بالهللات (100 = ريال)" };
const count = { type: "integer", minimum: 0 };
// إحداثيات مركز المدينة التقريبية داخل نطاق المملكة (1.8.0، INT-011).
const lat = nullable({ type: "number", minimum: 16, maximum: 33 });
const lng = nullable({ type: "number", minimum: 34, maximum: 56 });

const schemas = {
  // رد PostgREST عند خطأ دالة: الرمز في message والتفاصيل نص JSON في details.
  error: {
    title: "خطأ دالة",
    ...object({
      code: { const: errors.format.sqlstate },
      message: { enum: Object.keys(errors.errors) },
      details: nullable({ ...str, description: "نص JSON لكائن التفاصيل" }),
      hint: nullable(str),
    }),
  },

  "published-settings": {
    title: "رد get_published_settings",
    ...object({
      version: positive,
      published_at: time,
      settings: object({
        listing: object({
          title_min: positive, title_max: positive,
          description_min: positive, description_max: positive,
          daily_new_limit: positive, open_drafts_max: positive,
        }),
        media: object({
          images_min: positive, images_max: positive, image_max_bytes: positive,
          image_mime_types: { type: "array", minItems: 1, items: { enum: ["image/jpeg", "image/png"] } },
          video_enabled: bool, video_max_seconds: positive, video_max_bytes: positive,
        }),
        interaction: object({ message_max: positive, comment_max: positive, rating_max: positive }),
        rate_limits: object({
          messages_per_minute: positive, new_conversations_per_hour: positive,
          comments_per_minute: positive, reports_per_day: positive,
        }),
        follows: object({ saved_searches_max: positive, followed_sellers_max: positive }),
        bump: object({ interval_hours: { type: "integer", minimum: 24 } }),
      }),
      lookups: object({
        regions: { type: "array", items: object({ id: int, name_ar: str }) },
        // lat وlng منذ 1.8.0: null لمدينة بلا إحداثيات، وغائبان في الخوادم الأقدم.
        cities: { type: "array", items: object({ id: int, region_id: int, name_ar: str, lat, lng }, ["lat", "lng"]) },
        breeds: { type: "array", items: object({ id: int, name_ar: str, requires_note: bool }) },
      }),
    }),
  },

  account: {
    title: "رد get_my_account وupdate_my_profile وaccept_policies",
    ...object({
      id: uuid,
      display_name: nullable(str),
      region_id: nullable(int),
      avatar_path: nullable(str),
      status: en("account_status"),
      created_at: time,
      profile_complete: bool,
      pending_policies: {
        type: "array",
        items: object({ id: int, kind: en("policy_kind"), version: positive, title: str }),
      },
      can_publish: bool,
    }),
  },

  "listing-draft-patch": {
    title: "p_patch في save_listing_draft",
    description: "المفتاح الغائب لا يتغير، وnull يمسح القيمة. الحدود العليا للنصوص من الإعدادات المنشورة.",
    type: "object",
    additionalProperties: false,
    properties: {
      title: nullable(str),
      description: nullable(str),
      breed_id: nullable(int),
      breed_note: nullable({ ...str, maxLength: 80 }),
      sex: nullable(en("animal_sex")),
      age_months: nullable({ type: "integer", minimum: 1, maximum: 600 }),
      color: nullable({ ...str, maxLength: 60 }),
      region_id: nullable(int),
      city_id: nullable(int),
      health_notes: nullable({ ...str, maxLength: 2000 }),
      owner_declaration: bool,
      offer_type: nullable(en("offer_type")),
      price: nullable({ type: "number", exclusiveMinimum: 0, multipleOf: 0.01 }),
      auction_region_id: nullable(int),
      auction_city_id: nullable(int),
      auction_venue: nullable({ ...str, maxLength: 300 }),
      auction_starts_at: nullable({ ...time, description: "ISO 8601 بمنطقة زمنية؛ يحفظ UTC" }),
      auction_lat: nullable({ type: "number", minimum: -90, maximum: 90, description: "خط عرض موقع المزاد؛ يرسل مع auction_lng ويلزم عند الإرسال للمزاد (1.3.0)" }),
      auction_lng: nullable({ type: "number", minimum: -180, maximum: 180, description: "خط طول موقع المزاد؛ يرسل مع auction_lat (1.3.0)" }),
      contact_phone: nullable({ ...str, description: "رقم الاتصال: 05XXXXXXXX أو ‎+9665XXXXXXXX" }),
      contact_whatsapp_phone: nullable({ ...str, description: "رقم واتساب المستقل: 05XXXXXXXX أو ‎+9665XXXXXXXX (TEAM-DEC-012)" }),
      contact_call_enabled: { ...bool, description: "قديم ومشتق: contact_phone غير فارغ؛ يُتجاهل في patch ويحوَّل" },
      contact_whatsapp_enabled: { ...bool, description: "قديم ومشتق: contact_whatsapp_phone غير فارغ؛ يُتجاهل في patch ويحوَّل" },
    },
  },

  "listing-owner": {
    title: "رد دوال المعلن على الإعلان",
    ...object({
      listing: object({
        id: uuid,
        status: en("listing_status"),
        current_version_id: nullable(uuid),
        published_version_id: nullable(uuid),
        has_draft: bool,
        first_submitted_at: nullable(time),
        first_published_at: nullable(time),
        last_published_at: nullable(time),
        last_bumped_at: nullable(time),
        next_bump_at: nullable(time),
        status_changed_at: time,
        created_at: time,
      }),
      version: nullable(object({
        id: uuid, listing_id: uuid, version_no: positive, status: en("listing_version_status"),
        title: nullable(str), description: nullable(str),
        breed_id: nullable(int), breed_note: nullable(str),
        sex: nullable(en("animal_sex")), age_months: nullable(int), color: nullable(str),
        region_id: nullable(int), city_id: nullable(int),
        health_notes: nullable(str), owner_declaration_at: nullable(time),
        offer_type: nullable(en("offer_type")), price: nullable({ type: "number" }),
        auction_region_id: nullable(int), auction_city_id: nullable(int),
        auction_venue: nullable(str), auction_starts_at: nullable(time),
        auction_lat: nullable({ type: "number" }), auction_lng: nullable({ type: "number" }),
        contact_phone: nullable(str), contact_whatsapp_phone: nullable(str),
        contact_call_enabled: bool, contact_whatsapp_enabled: bool,
        contact_consent_at: nullable(time),
        settings_version: nullable(int), content_hash: nullable(str),
        submitted_at: nullable(time), decided_at: nullable(time),
        created_at: time, updated_at: time,
      })),
      media: {
        type: "array",
        items: object({
          id: uuid, kind: en("media_kind"), status: en("media_status"),
          bucket: str, object_path: str,
          mime_type: nullable(str), size_bytes: nullable(int),
          width: nullable(int), height: nullable(int), duration_seconds: nullable({ type: "number" }),
          sort_order: int, is_cover: bool,
          failure_reason: nullable({ enum: errors.media_failure_reasons.values }),
        }),
      },
    }),
  },

  "public-listing-card": {
    title: "صف من public_listing_cards",
    ...object({
      listing_id: uuid, owner_id: uuid, owner_display_name: str,
      title: str, offer_type: en("offer_type"),
      price: nullable({ type: "number" }), auction_starts_at: nullable(time), auction_passed: bool,
      breed_id: int, breed_name_ar: str, breed_note: nullable(str),
      sex: en("animal_sex"), age_months: int,
      region_id: int, region_name_ar: str, city_id: int, city_name_ar: str,
      cover_bucket: nullable(str), cover_path: nullable(str),
      first_published_at: time, visibility_updated_at: time, public_ref: str,
      auction_lat: nullable({ type: "number" }), auction_lng: nullable({ type: "number" }),
      view_count: int, favorite_count: int,
    }),
  },

  "public-listing-details": {
    title: "صف من public_listing_details",
    ...object({
      listing_id: uuid, owner_id: uuid, owner_display_name: str, owner_joined_at: time,
      title: str, description: str, offer_type: en("offer_type"),
      price: nullable({ type: "number" }),
      auction_region_id: nullable(int), auction_region_name_ar: nullable(str),
      auction_city_id: nullable(int), auction_city_name_ar: nullable(str),
      auction_venue: nullable(str), auction_starts_at: nullable(time), auction_passed: bool,
      breed_id: int, breed_name_ar: str, breed_note: nullable(str),
      sex: en("animal_sex"), age_months: int, color: nullable(str), health_notes: str,
      region_id: int, region_name_ar: str, city_id: int, city_name_ar: str,
      contact_phone: nullable(str), contact_whatsapp_phone: nullable(str),
      contact_call_enabled: bool, contact_whatsapp_enabled: bool,
      first_published_at: time, published_version_at: time, visibility_updated_at: time, public_ref: str,
      auction_lat: nullable({ type: "number" }), auction_lng: nullable({ type: "number" }),
      view_count: int, favorite_count: int,
    }),
  },

  // عنصر نتيجة البحث: أعمدة البطاقة نفسها.
  "search-result": {
    title: "رد search_listings",
    ...object({
      items: { type: "array", items: { $ref: `${BASE}/public-listing-card.schema.json` } },
      next_cursor: nullable({
        type: "object",
        description: "يمرر كما هو في p_cursor للصفحة التالية مع المرشحات والفرز نفسها",
        additionalProperties: false,
        properties: { ts: time, price: nullable({ type: "number" }), id: uuid },
        required: ["id"],
      }),
    }),
  },

  "listing-detail": {
    title: "رد get_listing",
    ...object({
      listing: { $ref: `${BASE}/public-listing-details.schema.json` },
      media: {
        type: "array",
        items: object({
          media_id: uuid, kind: en("media_kind"), bucket: str, object_path: str, mime_type: str,
          width: nullable(int), height: nullable(int), duration_seconds: nullable({ type: "number" }),
          sort_order: int, is_cover: bool,
        }),
      },
      is_favorite: bool,
    }),
  },

  "my-favorite": {
    title: "صف من my_favorites",
    description: "available=false: الإعلان لم يعد منشورًا؛ بقية الأعمدة فارغة.",
    ...object({
      listing_id: uuid, saved_at: time, available: bool,
      owner_id: nullable(uuid), owner_display_name: nullable(str),
      title: nullable(str), offer_type: nullable(en("offer_type")),
      price: nullable({ type: "number" }), auction_starts_at: nullable(time), auction_passed: nullable(bool),
      breed_id: nullable(int), breed_name_ar: nullable(str), breed_note: nullable(str),
      sex: nullable(en("animal_sex")), age_months: nullable(int),
      region_id: nullable(int), region_name_ar: nullable(str), city_id: nullable(int), city_name_ar: nullable(str),
      cover_bucket: nullable(str), cover_path: nullable(str), public_ref: nullable(str),
      auction_lat: nullable({ type: "number" }), auction_lng: nullable({ type: "number" }),
      view_count: nullable(int), favorite_count: nullable(int),
    }),
  },

  "my-conversation": {
    title: "صف من my_conversations",
    description: "listing_available=false: الإعلان لم يعد منشورًا وعنوانه وغلافه فارغان. writable=false: للقراءة فقط.",
    ...object({
      conversation_id: uuid, listing_id: uuid,
      my_role: { enum: ["BUYER", "SELLER"] },
      other_user_id: uuid, other_display_name: nullable(str),
      listing_available: bool, listing_title: nullable(str),
      cover_bucket: nullable(str), cover_path: nullable(str),
      writable: bool, muted: bool,
      last_message_at: nullable(time), last_message_body: nullable(str), last_message_sender_id: nullable(uuid),
      unread_count: int, created_at: time,
    }),
  },

  message: {
    title: "صف من messages",
    ...object({
      id: uuid, conversation_id: uuid, sender_id: uuid, body: str, request_id: uuid, created_at: time,
    }),
  },

  "public-comment": {
    title: "صف من public_comments",
    description: "state=HIDDEN أو DELETED: body فارغ.",
    ...object({
      comment_id: uuid, listing_id: uuid, parent_id: nullable(uuid), author_id: uuid,
      author_display_name: nullable(str), is_owner: bool,
      state: { enum: ["VISIBLE", "HIDDEN", "DELETED"] },
      body: nullable(str), edited_at: nullable(time), created_at: time,
    }),
  },

  "report-status": {
    title: "رد get_report_status",
    ...object({
      report_id: uuid, ref: str,
      status: { enum: ["OPEN", "IN_REVIEW", "CLOSED"] },
      target_type: { enum: ["LISTING", "ACCOUNT", "MESSAGE", "COMMENT"] },
      created_at: time, closed_at: nullable(time), response_text: nullable(str),
    }),
  },

  "my-saved-search": {
    title: "صف من my_saved_searches",
    ...object({ id: uuid, name: nullable(str), filters: { type: "object" }, created_at: time }),
  },

  "my-follow": {
    title: "صف من my_follows",
    ...object({
      user_id: uuid, display_name: nullable(str), region_id: nullable(int), region_name_ar: nullable(str),
      followed_at: time, published_listings_count: int,
    }),
  },

  "public-rating": {
    title: "صف من public_ratings",
    description: "التقييمات الظاهرة فقط؛ المخفي لا يظهر ولا يدخل في المتوسط.",
    ...object({
      rating_id: uuid, seller_id: uuid, rater_id: uuid, rater_display_name: nullable(str),
      score: { type: "integer", minimum: 1, maximum: 5 }, body: nullable(str),
      reply_body: nullable(str), reply_at: nullable(time), edited_at: nullable(time), created_at: time,
    }),
  },

  "my-received-rating": {
    title: "صف من my_received_ratings",
    ...object({
      rating_id: uuid, rater_id: uuid, rater_display_name: nullable(str),
      score: { type: "integer", minimum: 1, maximum: 5 }, body: nullable(str),
      status: { enum: ["VISIBLE", "HIDDEN"] }, reply_body: nullable(str),
      appeal_id: nullable(uuid), appeal_status: nullable({ enum: ["OPEN", "ACCEPTED", "REJECTED"] }),
      edited_at: nullable(time), created_at: time,
    }),
  },

  "rating-eligibility": {
    title: "رد get_rating_eligibility",
    ...object({
      eligible: bool,
      reason: { enum: ["SELF", "ALREADY_RATED", "BLOCKED", "NO_CONVERSATION", "NO_EXCHANGE"] },
      rating_id: uuid,
    }, ["reason", "rating_id"]),
  },

  "admin-stats": {
    title: "رد admin_stats",
    description: "أعداد تجميعية فقط.",
    type: "object",
    required: ["period", "generated_at", "accounts", "listings", "reports", "interaction", "follows", "ratings"],
    properties: {
      period: object({ from: time, to: time }), generated_at: time,
      accounts: { type: "object" }, listings: { type: "object" }, reports: { type: "object" },
      interaction: { type: "object" }, follows: { type: "object" }, ratings: { type: "object" },
    },
  },

  notification: {
    title: "صف من notifications",
    ...object({
      id: uuid, recipient_id: uuid,
      category: en("notification_category"),
      event: { enum: [
        "listing.approved", "listing.rejected", "listing.hidden", "listing.unhidden",
        "account.suspended", "account.reactivated",
        "message.received", "comment.created", "comment.replied", "follow.new_listing", "report.closed",
        "rating.received", "rating.replied", "rating.appeal_decided",
      ] },
      resource_type: { enum: ["listing", "account", "conversation", "report", "rating"] },
      resource_id: str,
      payload: { type: "object" },
      dedupe_key: str,
      read_at: nullable(time),
      created_at: time,
    }),
  },

  // الدفع عبر ميسر (TEAM-DEC-019، 1.7.0)
  "listing-payment-status": {
    title: "رد get_listing_payment_status",
    description: "حالة اشتراك الدفع لإعلان المالك. المبلغ بالهللات (2300 = 23 ريالًا).",
    ...object({
      listing_id: uuid, enforced: bool, amount_halalas: int, currency: { const: "SAR" },
      period_days: int, paid_until: nullable(time), active: bool, can_pay: bool,
    }),
  },

  // إدارة الدفع (TEAM-DEC-019، 1.8.0، ADMIN-SYNC-20261214)
  "payment-settings": {
    title: "رد admin_get_payment_settings وadmin_update_payment_settings",
    ...object({
      enforce_payment: bool,
      amount_halalas: { type: "integer", minimum: 100, maximum: 1000000 },
      currency: { const: "SAR" },
      period_days: { type: "integer", minimum: 1, maximum: 366 },
      // 1.10.0 (ADMIN-POLICIES-20261216): إلزام الموافقة على الشروط وسياسة الدفع قبل الدفع.
      require_policy_consent: bool,
      updated_at: time,
    }),
  },

  "payment-admin": {
    title: "عنصر في رد admin_list_payments",
    description: "دفعة اشتراك واحدة. لا بيانات بطاقات؛ مراجع ميسر للمطابقة فقط.",
    ...object({
      id: uuid, status: { enum: ["INITIATED", "PAID"] }, amount_halalas: halalas, currency: { const: "SAR" },
      period_days: positive, created_at: time, paid_at: nullable(time),
      moyasar_invoice_id: nullable(str), moyasar_payment_id: nullable(str),
      listing_id: uuid, public_ref: nullable(str), listing_status: en("listing_status"), listing_deleted: bool,
      title: nullable(str), owner_id: uuid, owner_display_name: nullable(str),
    }),
  },

  "payment-stats": {
    title: "رد admin_payment_stats",
    description: "الشهر بتوقيت الرياض. المبالغ بالهللات.",
    ...object({
      as_of: time,
      month_start: time,
      settings: { $ref: "payment-settings.schema.json" },
      revenue: object({
        month_halalas: halalas, month_count: count, last_30d_halalas: halalas,
        total_halalas: halalas, total_count: count,
      }),
      monthly: {
        type: "array", minItems: 6, maxItems: 6,
        items: object({ month: { type: "string", pattern: "^[0-9]{4}-[0-9]{2}$" }, amount_halalas: halalas, count }),
      },
      subscriptions: object({ active: count, expiring_7d: count, overdue_published: count, auto_expired: count }),
      published_without_subscription: count,
      initiated_24h: count,
    }),
  },

  "listing-subscription-admin": {
    title: "رد admin_get_listing_subscription",
    description: "payments لمن يملك payments.read، وإلا null.",
    ...object({
      listing_id: uuid, enforced: bool, paid_until: nullable(time), active: bool, auto_expired: bool,
      updated_at: nullable(time), paid_count: count,
      payments: nullable({
        type: "array", maxItems: 20,
        items: object({
          id: uuid, status: { enum: ["INITIATED", "PAID"] }, amount_halalas: halalas, currency: { const: "SAR" },
          period_days: positive, created_at: time, paid_at: nullable(time),
        }),
      }),
    }),
  },

  // الدعايات التجارية (TEAM-DEC-017، 1.6.0)
  "promotion-public": {
    title: "عنصر items في رد list_active_promotions",
    description: "ما يعرضه التطبيق فقط؛ بلا عدادات ولا منشئ. الصورة في bucket ‏promotions العام.",
    ...object({
      id: uuid, title: str, body: nullable(str), advertiser_name: str, image_path: str,
      action_type: en("promotion_action"), action_value: nullable(str),
    }),
  },

  "active-promotions": {
    title: "رد list_active_promotions",
    ...object({
      enabled: bool,
      feed_interval: { type: "integer", minimum: 4, maximum: 30 },
      items: { type: "array", maxItems: 20, items: { $ref: "promotion-public.schema.json" } },
    }),
  },

  "promotion-admin": {
    title: "دعاية في ردود admin_list_promotions وadmin_get_promotion وadmin_save_promotion وadmin_set_promotion_status",
    ...object({
      id: uuid, title: str, body: nullable(str), advertiser_name: str, image_path: str,
      action_type: en("promotion_action"), action_value: nullable(str),
      placements: { type: "array", minItems: 1, uniqueItems: true, items: en("promotion_placement") },
      region_ids: nullable({ type: "array", minItems: 1, items: positive }),
      starts_at: time, ends_at: nullable(time),
      priority: { type: "integer", minimum: 0, maximum: 100 },
      status: en("promotion_status"),
      impression_count: { type: "integer", minimum: 0 }, click_count: { type: "integer", minimum: 0 },
      created_by: nullable(uuid), updated_by: nullable(uuid), created_at: time, updated_at: time,
    }),
  },

  "promotion-input": {
    title: "p_payload في admin_save_promotion",
    description: "النصوص تنظف من المسافات الزائدة؛ action_value يهمل مع NONE، ويوحد رقم الجوال إلى +9665XXXXXXXX.",
    ...object({
      title: { type: "string", minLength: 2, maxLength: 60 },
      body: nullable({ type: "string", maxLength: 140 }),
      advertiser_name: { type: "string", minLength: 2, maxLength: 60 },
      image_path: { type: "string", maxLength: 120, pattern: "^[0-9a-f-]{36}/[A-Za-z0-9._-]+$" },
      action_type: en("promotion_action"),
      action_value: nullable(str),
      placements: { type: "array", minItems: 1, items: en("promotion_placement") },
      region_ids: nullable({ type: "array", minItems: 1, items: positive }),
      starts_at: time, ends_at: nullable(time),
      priority: { type: "integer", minimum: 0, maximum: 100 },
    }, ["body", "action_value", "region_ids", "ends_at", "priority"]),
  },

  "promotion-settings": {
    title: "رد admin_get_promotion_settings وadmin_update_promotion_settings",
    ...object({
      enabled: bool, feed_interval: { type: "integer", minimum: 4, maximum: 30 },
      updated_by: nullable(uuid), updated_at: time,
    }),
  },

  // السياسات والمستندات القانونية (1.10.0، ADMIN-POLICIES-20261216)
  "public-policies": {
    title: "رد get_public_policies",
    description: "السياسات المنشورة السارية غير المؤرشفة بترتيب العرض، دون المحتوى.",
    type: "array",
    items: object({
      kind: en("policy_kind"), slug: str, name_ar: str, document_id: positive, version: positive,
      title: str, summary: nullable(str), effective_at: time, published_at: time, is_placeholder: bool,
    }),
  },

  "public-policy": {
    title: "رد get_public_policy",
    description: "content بصيغة content_format: MARKDOWN وفق api/policy-content.md، أو PLAIN لإصدار قديم بلا محتوى منسق. body نص عادي دائمًا (للإصدارات السابقة من التطبيق).",
    ...object({
      kind: en("policy_kind"), slug: str, name_ar: str, document_id: positive, version: positive,
      title: str, summary: nullable(str), content: str, content_format: { enum: ["PLAIN", "MARKDOWN"] },
      body: str, change_summary: nullable(str), effective_at: time, published_at: time, is_placeholder: bool,
    }),
  },

  "business-profile-public": {
    title: "رد get_business_profile",
    description: "الحقول المعبأة فقط؛ غير المعبأ لا يظهر في الرد.",
    ...object({
      platform_name: str, legal_name: str, trade_name: str, cr_number: str, unified_number: str,
      vat_number: str, national_address: str, email: str, phone: str, whatsapp: str,
      working_hours: str, website: str,
    }, ["legal_name", "trade_name", "cr_number", "unified_number", "vat_number", "national_address",
      "email", "phone", "whatsapp", "working_hours", "website"]),
  },

  "payment-terms": {
    title: "رد get_payment_terms",
    description: "ما يعرض قبل الدفع. policies: الإصداران الساريان من TERMS وPAYMENT_REFUND (يرسل معرفاهما إلى accept_payment_policies). policies_complete = false قبل نشر النصين.",
    ...object({
      amount_halalas: halalas, currency: { const: "SAR" }, period_days: positive,
      renewal: { const: "MANUAL" }, enforce_payment: bool, consent_required: bool,
      consent_valid_minutes: positive,
      policies: {
        type: "array", maxItems: 2,
        items: object({
          kind: { enum: ["TERMS", "PAYMENT_REFUND"] }, slug: str, document_id: positive, version: positive,
          title: str, is_placeholder: bool,
        }),
      },
      policies_complete: bool,
    }),
  },

  "payment-policies-accepted": {
    title: "رد accept_payment_policies",
    description: "الموافقة صالحة حتى valid_until لبدء الدفع (create-payment).",
    ...object({
      listing_id: uuid, accepted_at: time, valid_until: time, amount_halalas: halalas,
      currency: { const: "SAR" }, period_days: positive,
      document_ids: { type: "array", minItems: 2, maxItems: 2, items: positive },
    }),
  },

  "policy-version": {
    title: "إصدار سياسة في دوال الإدارة",
    description: "content وbody وcontent_format مع الإصدار الكامل فقط (admin_get_policy_version، والساري والمجدول في admin_get_policy، ورد admin_publish_policy).",
    ...object({
      id: positive, kind: en("policy_kind"), version: positive, title: str, summary: nullable(str),
      change_summary: nullable(str), requires_reconsent: bool, is_placeholder: bool,
      status: { enum: ["CURRENT", "SUPERSEDED", "SCHEDULED", "WITHDRAWN"] },
      published_at: time, effective_at: time, published_by: nullable(uuid), published_by_email: nullable(str),
      restored_from_id: nullable(positive), withdrawn_at: nullable(time), withdrawn_by: nullable(uuid),
      withdrawn_reason: nullable(str), content_length: count,
      content: str, body: str, content_format: { enum: ["PLAIN", "MARKDOWN"] },
      returned_to_draft: bool,
    }, ["content", "body", "content_format", "returned_to_draft"]),
  },

  "policy-draft": {
    title: "مسودة سياسة في دوال الإدارة",
    description: "content مع المسودة الكاملة فقط (admin_get_policy، ورد الحفظ والاستعادة).",
    ...object({
      kind: en("policy_kind"), title: str, summary: nullable(str), change_summary: nullable(str),
      requires_reconsent: bool, based_on_id: nullable(positive), restored_from_id: nullable(positive),
      lock_version: positive, created_at: time, created_by: nullable(uuid), updated_at: time,
      updated_by: nullable(uuid), updated_by_email: nullable(str), content_length: count,
      unresolved_placeholders: bool, content: str,
    }, ["content"]),
  },

  "policy-admin": {
    title: "عنصر في رد admin_list_policies، ورد admin_get_policy وadmin_set_policy_archived",
    ...object({
      kind: en("policy_kind"), slug: str, name_ar: str, public_path: str, sort_order: int,
      is_archived: bool, archived_at: nullable(time),
      status: { enum: ["DRAFT", "PUBLISHED", "SCHEDULED", "ARCHIVED"] },
      current: nullable({ $ref: "policy-version.schema.json" }),
      scheduled: nullable({ $ref: "policy-version.schema.json" }),
      draft: nullable({ $ref: "policy-draft.schema.json" }),
      latest_version: nullable(positive), last_modified_at: nullable(time),
      last_modified_by: nullable(uuid), last_modified_by_email: nullable(str),
    }),
  },

  "business-profile-admin": {
    title: "رد admin_get_business_profile وadmin_update_business_profile",
    ...object({
      platform_name: str, legal_name: nullable(str), trade_name: nullable(str), cr_number: nullable(str),
      unified_number: nullable(str), vat_number: nullable(str), national_address: nullable(str),
      email: nullable(str), phone: nullable(str), whatsapp: nullable(str), working_hours: nullable(str),
      website: nullable(str), updated_at: time, updated_by: nullable(uuid), updated_by_email: nullable(str),
    }),
  },

  "policy-consent-admin": {
    title: "عنصر في رد admin_list_policy_consents",
    description: "لا أرقام هواتف. حقول الدفع لسياق PAYMENT فقط.",
    ...object({
      id: positive, user_id: uuid, user_display_name: nullable(str), document_id: positive,
      kind: en("policy_kind"), version: positive, accepted_at: time,
      context: { enum: ["ACCOUNT", "PAYMENT"] }, channel: nullable({ enum: ["WEB", "ANDROID", "IOS"] }),
      listing_id: nullable(uuid), quoted_amount_halalas: nullable(halalas), quoted_period_days: nullable(positive),
    }),
  },

  "policy-consent-stats": {
    title: "رد admin_policy_consent_stats",
    ...object({
      generated_at: time, profiles_total: count, require_payment_consent: bool,
      items: {
        type: "array",
        items: object({
          kind: en("policy_kind"), document_id: positive, version: positive, account_consent_required: bool,
          baseline_version: nullable(positive), account_consents_current: count, users_satisfied: nullable(count),
          payment_acceptances_30d: count, payment_acceptances_total: count,
        }),
      },
    }),
  },
};

mkdirSync("contracts/schemas", { recursive: true });
for (const [name, schema] of Object.entries(schemas)) {
  const document = {
    $schema: "https://json-schema.org/draft/2020-12/schema",
    $id: `${BASE}/${name}.schema.json`,
    ...schema,
  };
  writeFileSync(`contracts/schemas/${name}.schema.json`, JSON.stringify(document, null, 2) + "\n");
  console.log(`schema: ${name}.schema.json`);
}
