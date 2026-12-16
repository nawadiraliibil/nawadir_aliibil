# سجل تغييرات العقد

سجل إضافة فقط. الأحدث في الأعلى. كل قيد يذكر المهمة والترحيلات المرتبطة.

## 1.10.0 — 2026-12-16

السياسات والمستندات القانونية، وموافقة الدفع، وبيانات المنشأة (ADMIN-POLICIES-20261216؛ TEAM-DEC-023؛ INT-015). **إضافي غير كاسر.** إسناد صريح من المالك لـ`supabase/` و`contracts/` في هذه المهمة، على مشروع التطوير فقط. الترحيلات الثلاثة منشورة على مشروع التطوير عبر MCP بعد تشغيلها مع اختباراتها في معاملة متراجع عنها: `20261216172713_policy_kinds` و`20261216174143_policy_management` و`20261216181300_policy_function_comments` (تعليقات الدوال فقط). **لم تطبق على الإنتاج.**

- `policy_kind` يضيف `PAYMENT_REFUND` و`ADVERTISING` و`COMPLAINTS` و`ACCOUNT_DELETION` (`api/enums.json`). القيمتان القديمتان كما هما.
- جداول جديدة بلا وصول مباشر لأي دور عميل:
  - `policies`: ست سياسات بمسارات عامة ثابتة: `terms` و`privacy` و`refund-policy` و`advertising-policy` و`contact` و`account-deletion`.
  - `policy_drafts`: مسودة واحدة لكل سياسة بقفل `lock_version` يمنع الكتابة فوق تعديل متزامن.
  - `business_profile`: صف واحد. عبئ اسم المنصة والبريد والموقع فقط، والبقية تنتظر المالك.
- `policy_documents` يتوسع بإضافة أعمدة فقط: `content` (Markdown مقيد، `api/policy-content.md`) و`summary` و`change_summary` و`requires_reconsent` و`effective_at` (النشر المجدول) و`published_by` و`restored_from_id` و`withdrawn_*`.
  - مشغل يمنع تعديل الإصدار المنشور بأثر رجعي.
  - `body` يولده الخادم من `content` نصًا عاديًا للإصدارات القديمة من التطبيق.
- `policy_consents` (إضافة فقط، ومشغل يمنع التعديل): `id` و`context` (`ACCOUNT`|`PAYMENT`) و`channel` (`WEB`|`ANDROID`|`IOS`) و`listing_id` و`quoted_amount_halalas` و`quoted_period_days`. المستخدم يقرأ صفوفه كما كان، والآن مع هذه الأعمدة.
- `payment_settings.require_policy_consent` مغلق افتراضيًا. `listing_payments.policy_document_ids` و`policy_accepted_at` يربطان الدفعة بالإصدارات التي وافق عليها المعلن.
- القدرات الجديدة: `policies.view` و`policies.edit` و`policies.publish` (تشمل بيانات المنشأة) و`policies.consents.read`. المدير يملكها ضمنًا، وتمنح للمشرف من شاشة الموظفين. تبديل موافقة الدفع بالقدرة القائمة `settings.manage`.
- دوال عامة (زائر ومستخدم):
  - `get_public_policies` و`get_public_policy(p_slug)`. السياسة غير المنشورة أو المؤرشفة أو التي لم تسر بعد ترفع `NOT_FOUND`.
  - `get_business_profile`: الحقول المعبأة فقط.
  - `get_payment_terms`: المبلغ والمدة من إعدادات الدفع، والتجديد `MANUAL`، وإصدارا الشروط والاسترداد الساريان، و`consent_required`.
- دوال المستخدم:
  - `accept_payment_policies(p_listing_id, p_document_ids, p_amount_halalas, p_period_days, p_channel)`: يرفض إن تغير الإصدار أو السعر، والموافقة صالحة 60 دقيقة.
  - `accept_policies(p_document_ids, p_channel default null)`: **التوقيع تغير** بحذف الدالة وإعادة إنشائها، والاستدعاء القديم بالوسيط الواحد يعمل كما كان.
- **سلوك محفوظ للإصدارات الحالية:**
  - `get_current_policies` يبقى على `TERMS` و`PRIVACY` فقط، بالشكل نفسه.
  - `begin_listing_payment` لا يتغير ما دام `require_policy_consent` مغلقًا.
  - عند التفعيل يرفع `begin_listing_payment` الرمز القائم `POLICIES_NOT_ACCEPTED`. تفاصيله: `context` = `PAYMENT`، و`reason`: `missing` أو `policy_changed` أو `price_changed`، و`document_ids`، و`amount_halalas`، و`currency`، و`period_days` (`api/errors.json`).
  - لا رمز خطأ جديد. **ملاحظة:** `_shared/http.ts` في دوال Edge لا يعرف هذا الرمز فيعيد HTTP 500 والجسم سليم. سجلت مهمة خلفية لتعيينه إلى 409.
  - التفعيل مشروط بنشر الشروط وسياسة الدفع والاسترداد نهائيتين (لا نص مؤقت)، **وبعد صدور إصدار الجوال الذي يرسل الموافقة**.
- دوال الإدارة الخمس عشرة:
  - `admin_list_policies` و`admin_get_policy` و`admin_list_policy_versions` و`admin_get_policy_version`.
  - `admin_save_policy_draft` و`admin_discard_policy_draft` و`admin_restore_policy_version` و`admin_publish_policy` (فوري أو مجدول) و`admin_cancel_scheduled_policy` و`admin_set_policy_archived`.
  - `admin_policy_consent_stats` و`admin_list_policy_consents` (بلا أرقام هواتف).
  - `admin_get_business_profile` و`admin_update_business_profile`.
  - `admin_set_payment_policy_consent`.
- أحداث سجل الإجراءات:
  - `policy.draft_seeded` و`policy.draft_saved` و`policy.draft_discarded` و`policy.version_restored`.
  - `policy.published` و`policy.scheduled` و`policy.schedule_cancelled` و`policy.archived` و`policy.unarchived`.
  - `business_profile.updated` و`payment.policy_consent_updated`.
- النشر يحدّث الموقع والتطبيق دون إصدار جديد. النشر يرفض المحتوى الذي فيه علامات `[[...]]` أو HTML أو روابط غير مسموحة، كما في `private.policy_content_problems`.
- المخططات الجديدة:
  - `public-policies` و`public-policy` و`business-profile-public` و`payment-terms` و`payment-policies-accepted`.
  - `policy-version` و`policy-draft` و`policy-admin` و`business-profile-admin` و`policy-consent-admin` و`policy-consent-stats`.
  - محدثة: `payment-settings` (`require_policy_consent`) و`account` (قيم `policy_kind`). بقية ملفات `schemas/` أعيد توليدها دون تغيير في المحتوى (نهايات الأسطر فقط).
- `api/policy-content.md`: مواصفة النص المنسق والعرض.
- `fixtures/policy-content.json`: عشر حالات مطابقة يلتزم بها كل عارض.
  - على مشروع التطوير تطابق `private.policy_content_problems` و`policy_plain_text` العارض المرجعي في الحالات العشر.
  - العارض المرجعي: `web_platform/landing/lib/policy-markdown.mjs`.
- أمثلة من ردود مشروع التطوير الفعلية:
  - `public-policies.json` و`public-policy.json` (النصان المؤقتان للشروط والخصوصية).
  - `payment-terms.json` و`business-profile-public.json`.
  - `admin-whoami.json`: أضيفت القدرات الأربع، فصارت 18.
  - **تحققت بـajv مقابل المخططات** (`ajv-cli@5` و`ajv-formats@3`، draft 2020-12): الأمثلة الأربعة الجديدة صالحة، وكذلك `account-new.json` و`account-ready.json` بعد تحديث مخطط `account`.
  - فحص عكسي: ست نسخ مُفسدة عمدًا رُفضت كلها، منها حقل إداري (`updated_by_email`) في بيانات المنشأة العامة، و`renewal` غير `MANUAL`.
  - المخططات الإدارية السبعة و`payment-policies-accepted` بلا أمثلة، لأن ردودها فيها بيانات موظفين أو مستخدمين، كما في 1.8.0.
- `rpc.yaml` بـ125 دالة، مولد بـ`build_rpc.mjs` و`RPC_FUNCTIONS_JSON`:
  - 102 دالة لم تتغير، أعيد بناؤها من `rpc.yaml` السابق وتطابقت بصمتها (md5) مع قائمة مشروع التطوير.
  - 23 دالة جديدة أو متغيرة من مشروع التطوير.
  - بصمة ترتيب الأسماء مطابقة لترتيب القاعدة.
  - المحذوف من الملف: سطر الإصدار، ووصف `accept_policies` القديم ووسيطه، ووصف `begin_listing_payment` القديم وملاحظته.
- `generated/database.types.ts`:
  - حُدّث بسكربت يضيف إلى الملف القائم الجداول الثلاثة والأعمدة الجديدة والدوال الإحدى والعشرين الجديدة أو المتغيرة (العامة الأربع، والإدارية الخمس عشرة، و`accept_payment_policies`، و`accept_policies` بوسيطها الجديد) وقيم `policy_kind`، بدل إعادة توليده كاملًا.
  - `id` في `policy_consents` بنوع `never` عند الإدخال والتعديل.
  - اللوحة تمر بـ`tsc -b`. يوصى بمقارنته بمخرج المولد عند التشغيل التالي.
- `read-surface.md`: الدوال العامة والإدارية الجديدة، والجداول المغلقة، وأعمدة `policy_consents`.
- مسودات النصوص الست في `supabase/scripts/policies/drafts/`:
  - حُمّلت على مشروع التطوير مسوداتٍ (القفل 1) بـ`seed_policy_drafts.sql`، وتطابقت بصمة كل نص.
  - **لم ينشر أي منها**: كلها تحوي علامات استكمال تمنع النشر، والمنشور للعامة ما زال النصين المؤقتين للشروط والخصوصية.
- اختبارات قاعدة البيانات، شُغلت على مشروع التطوير في معاملات متراجع عنها:
  - `supabase/tests/database/31_policy_management.test.sql`: ‏124/124.
  - `99_api_surface` محدث: ‏4/4.
  - انحدار: `05` ‏27/27، و`09` ‏81/81، و`28` ‏31/31، و`29` ‏46/46.
  - `10` و`12` و`24` تفشل على مشروع التطوير لأنها تفترض قاعدة فارغة: أعداد كاملة للجداول، ومدير موجود، وإلزام الدفع المفعل، وبحث محفوظ قائم. الفشل سابق ولا علاقة له بهذا الإصدار. سجلت مهمة لجعلها مستقلة عن البيانات.

## 1.9.0 — 2026-12-15

الدفع داخل التطبيق: بطاقة وApple Pay (TEAM-DEC-021؛ INT-013؛ MOBILE-PAY-INAPP-20261212). **إضافي غير كاسر؛ طبق على مشروع التطوير 2026-12-15 مع دوال Edge الثلاث. (1.8.0 إصدار ADMIN-SYNC-20261214 في origin/main.)**

- الترحيل `20261215032706_in_app_payments`: `begin_listing_payment` يقبل `p_direct` (افتراضيه false)؛ `list_pending_payments` يعيد أيضًا الدفعات بلا فاتورة (`invoice_id` = null)؛ `complete_listing_payment` يقبل `p_invoice_id` = null لدفعة معرفها لدى ميسر هو معرف صف الدفعة.
- `create-payment` يقبل `in_app: true` ويعيد `{payment_id, amount_halalas, publishable_key}` دون فاتورة. سر جديد: `MOYASAR_PUBLISHABLE_KEY`. دون `in_app` لا يتغير الرد.
- `confirm-payment` و`moyasar-webhook` يتحققان من الدفعة المباشرة من `/payments/{id}`.
- `rpc.yaml` عدلت يدويًا.

## 1.8.0 — 2026-12-14

إدارة الدفع وإحداثيات المدن (ADMIN-SYNC-20261214؛ TEAM-DEC-019؛ INT-012؛ INT-011). **إضافي غير كاسر.** إسناد صريح من المالك لـ`supabase/` و`contracts/` في هذه المهمة. الترحيلان منشوران على مشروع التطوير عبر MCP بعد تشغيلهما مع اختباراتهما في معاملة متراجع عنها: `20261214170548_admin_payments` و`20261214171312_city_coordinates`.

- **حالة 1.7.0 على مشروع التطوير:** الترحيل `20261207100000_listing_payments` مطبق فعلًا هناك ودوال Edge الثلاث منشورة، والإنفاذ مفعل منذ 2026-12-12 (خلافًا لعبارة «لم يطبق بعد» في قيد 1.7.0، التي تبقى كما كتبت).
- القدرة الجديدة `payments.read` (TEAM-DEC-020؛ تمنح للمشرف؛ المدير يملكها ضمنًا): الاطلاع على المدفوعات والاشتراكات والإيراد. تعديل إعدادات الدفع بالقدرة القائمة `settings.manage`.
- دوال الإدارة: `admin_get_payment_settings` و`admin_update_payment_settings(p_enforce_payment, p_amount_halalas, p_period_days, p_note)` (يسري فورًا؛ حدث سجل الإجراءات `payment.settings_updated` بالقيم السابقة والجديدة) و`admin_list_payments` (تصفية وبحث ومؤشر `(created_at, id)`) و`admin_payment_stats` (إيراد الشهر بتوقيت الرياض و30 يومًا والإجمالي وآخر ستة أشهر، والاشتراكات السارية والمنتهية قريبًا والمتأخرة والمؤرشفة بالانتهاء، والمنشور بلا اشتراك) و`admin_get_listing_subscription`. لا بيانات بطاقات ولا رابط الفاتورة في أي رد.
- `cities.lat` و`cities.lng` (اختياريان معًا، بقيد نطاق المملكة)، معبآن من جدول الجوال المضمن بمطابقة الاسم داخل المنطقة (149 من 152 مدينة على مشروع التطوير؛ الباقي بلا إحداثيات حتى تضاف من اللوحة). `get_published_settings` يعيدهما في `lookups.cities` (null لمدينة بلا إحداثيات).
- `admin_upsert_city` يقبل `p_lat` و`p_lng` و`p_clear_coordinates` الاختيارية. **التوقيع تغير** (حذف الدالة وإعادة إنشائها، لا تحميل زائد، كي لا يلتبس استدعاء PostgREST)، لكن الاستدعاء بالوسائط الأربعة القديمة يعمل كما كان ويبقي الإحداثيات.
- المخططات: `payment-settings` و`payment-admin` و`payment-stats` و`listing-subscription-admin`، و`published-settings` (المفتاحان `lat` و`lng` اختياريان في عنصر المدينة).
- `rpc.yaml` بـ105 دوال، مولد بـ`build_rpc.mjs` من قائمة دوال مشروع التطوير (خيار جديد `RPC_FUNCTIONS_JSON` لقراءة القائمة من ملف دون Docker). الترتيب صار ترتيب القاعدة فانتقل `block_user` و`list_pending_payments` (أدرجا يدويًا في 1.7.0).
- `generated/database.types.ts` مولد من مشروع التطوير عبر MCP: يضيف جداول الدفع (لم تكن في الأنواع منذ 1.7.0) والدوال الجديدة والعمودين. مولد MCP يختلف شكليًا عن Supabase CLI: الدالة بلا وسائط `Args: Record<PropertyKey, never>` لا `never`، وأعمدة jsonb الإلزامية `NonNullable<Json>`، ولا `graphql_public`. اللوحة تقبل الشكلين (`web_platform/src/admin/lib/rpc.ts`). الجوال لا يستورد هذا الملف.
- `fixtures/admin-whoami.json` حُدّث من رد `admin_whoami` الفعلي على مشروع التطوير (أضيفت `payments.read`). لا أمثلة لدوال الدفع الجديدة (ردود مشروع التطوير فيها بيانات دفع حقيقية)، ولم تحدَّث `published-settings.json`. الجوال يقرأ `lat`/`lng` اختياريين (MOBILE-SYNC-20261212).
- اختبارات: `supabase/tests/database/29_admin_payments.test.sql` (46) و`30_city_coordinates.test.sql` (22) و`99_api_surface` محدث؛ شُغلت على مشروع التطوير في معاملات متراجع عنها: 46/46 و22/22 و4/4.

## 1.7.0 — 2026-12-07

الدفع عبر ميسر (TEAM-DEC-019؛ INT-012؛ MOBILE-PAY-20261207). **إضافي غير كاسر ما دام الإنفاذ مغلقًا (الافتراضي).** الترحيل `20261207100000_listing_payments` طبق على مشروع التطوير 2026-12-12 مع دوال Edge الثلاث؛ الإنفاذ مغلق.

- الجداول `payment_settings` (صف واحد: `enforce_payment` مغلق افتراضيًا، `amount_halalas` = 2300، `period_days` = 30) و`listing_payments` و`listing_subscriptions`، بلا وصول مباشر لأي دور عميل.
- رمز الخطأ الجديد `PAYMENT_REQUIRED` (تفاصيل: `listing_id` و`amount_halalas` و`currency`). **يرفعه `submit_listing` فقط حين يفعّل الإنفاذ** وللنشر من `DRAFT` بلا اشتراك ساري؛ تعديل المنشور لا يتطلب دفعًا. لا يصل العميل ما دام الإنفاذ مغلقًا، فلا كسر للإصدارات الحالية؛ لكن الإصدار القديم من التطبيق سيعرض له رسالة عامة بعد التفعيل، فيُفعّل الإنفاذ بعد نشر إصدار الجوال الجديد.
- دالة المالك `get_listing_payment_status(p_listing_id)` (مخطط `listing-payment-status`).
- دوال service_role فقط: `begin_listing_payment` و`attach_payment_invoice` و`list_pending_payments` و`complete_listing_payment` و`expire_unpaid_listings`.
- دوال Edge: `create-payment` و`confirm-payment` (بجلسة المستخدم) و`moyasar-webhook` (`verify_jwt = false`؛ يحميه `secret_token` وإعادة جلب الفاتورة من ميسر).
- `rpc.yaml` عدلت **يدويًا** (6 دوال و`submit_listing` و`version`) لتعذر تشغيل `build_rpc.mjs`؛ يجب تشغيله على قاعدة محلية للتأكد من التطابق قبل اعتماد 1.7.0. كذلك `error.schema.json` (أضيف `PAYMENT_REQUIRED`) و`listing-payment-status.schema.json`.
- لا مثال في `fixtures/` لـ`get_listing_payment_status` بعد (تسجل الأمثلة من رد الخادم الفعلي).

## 1.6.0 — 2026-11-26

الدعايات التجارية (TEAM-DEC-017؛ INT-010؛ MOBILE-PROMO-20261126). **إضافي غير كاسر.** الترحيل `20261126110000_promotions` منشور على مشروع التطوير (عبر MCP؛ أعيد رقم إصداره في سجل الترحيلات من 20261126090858 ليأتي بعد `profile_avatar`).

- الجداول `promotions` و`promotion_settings` (صف واحد) و`promotion_event_log`، بلا وصول مباشر لأي دور عميل. نوعا enum ‏`promotion_status` (`ACTIVE|PAUSED|ARCHIVED`) و`promotion_action` (`URL|WHATSAPP|CALL|NONE`)، والمواضع `HOME_FEED|SEARCH_RESULTS` (`api/enums.json`: ‏`promotion_status` و`promotion_action` و`promotion_placement`).
- القدرة الجديدة `promotions.manage` (تمنح للمشرف؛ ليست من قدرات المدير وحده). `admin_whoami` للمدير يعيدها؛ المثال `admin-whoami.json` محدث بها (تحقق من رد الخادم).
- bucket عام `promotions` (‏1 ميغابايت؛ jpeg وpng وwebp)؛ الرفع والحذف للموظف بالقدرة (`api/storage.md`).
- دوال التطبيق (زائر ومستخدم): `list_active_promotions(p_placement, p_region_id)` ← `{enabled, feed_interval, items}`؛ `record_promotion_event(p_promotion_id, p_kind, p_device_id)` ← boolean (ظهور مرة في الساعة ونقر مرة في الدقيقة لكل مشاهد).
- دوال الإدارة (`promotions.manage`): `admin_list_promotions`، `admin_get_promotion`، `admin_save_promotion(p_id, p_payload)`، `admin_set_promotion_status`، `admin_get_promotion_settings`، `admin_update_promotion_settings(p_enabled, p_feed_interval)`. أحداث سجل الإجراءات: `promotion.created` و`promotion.updated` و`promotion.status_changed` و`promotion.settings_updated`.
- **اختلاف عن مقترح INT-010:** إعدادات العرض في جدول مستقل `promotion_settings` بدالتين، لا مفتاحين في `platform_settings`، لأن مسار الإعدادات المنشورة بإصدارات يمس مخطط الإعدادات ونموذج اللوحة والجوال معًا، والفاصل إعداد تشغيلي. `list_active_promotions` تعيد الفاصل مع القائمة فلا يحتاج التطبيق `get_published_settings` له. ولا `p_request_id` في `admin_save_promotion` (كبقية دوال القوائم في الإدارة).
- المخططات: `promotion-public` و`active-promotions` و`promotion-admin` و`promotion-input` و`promotion-settings`. الأمثلة من ردود الخادم الفعلية في معاملة متراجع عنها على مشروع التطوير: `active-promotions.json` و`admin-promotion.json` و`admin-list-promotions.json` و`promotion-settings.json` (تحققت بـajv مقابل المخططات).
- `rpc.yaml` بـ94 دالة (الإصدار في الملف كان 1.4.0 فصار 1.6.0)؛ الأنواع المولدة (`public` من الخادم، 154 سطرًا مضافًا)؛ `read-surface.md` و`storage.md`.
- اختبارات: `supabase/tests/database/27_promotions.test.sql` (65) و`99_api_surface` محدث؛ شُغلت على مشروع التطوير في معاملة متراجع عنها (لا Docker على جهاز التنفيذ): 65/65 و4/4.

## 1.5.0 — 2026-11-26

الصورة الشخصية (MOBILE-AVATAR-20261126؛ الترحيل `20261126100000_profile_avatar`). إضافي؛ لا تغيير كاسر.

- `profiles.avatar_path` (نص فارغ افتراضيًا) ومفتاح `avatar_path` جديد في رد الحساب (`get_my_account` و`update_my_profile` و`accept_policies` و`set_my_avatar`)، فارغ إن لم تُضبط صورة. مخطط `account` يوجبه (nullable)؛ على عملاء الإدارة أو الويب الذين يتحققون صارمًا من المخطط تحديثه.
- `set_my_avatar(p_path text)` (مستخدم): يضبط الصورة من ملف مرفوع في `avatars/{uid}/` أو يمسحها بـ`null`، ويعيد رد الحساب؛ `VALIDATION_FAILED` (حقل `avatar_path`) لمسار خارج مجلد المستخدم أو ملف غير موجود أو مشوّه؛ `ACCOUNT_SUSPENDED` للحساب الموقوف. الملف القديم يحذفه العميل بعد النجاح.
- bucket عام `avatars` (2 ميغابايت؛ jpeg وpng وwebp) برفع وحذف في مجلد صاحب الحساب فقط. رابط العرض: `getPublicUrl(avatar_path)`.
- لم تُضف الصورة بعد إلى بطاقات الإعلانات والمعلن والتعليقات؛ إضافتها لاحقًا تغيير إضافي منفصل.
- المخططات: `account` وأمثلة `account-new` و`account-ready`؛ `rpc.yaml` بـ86 دالة؛ الأنواع المولدة.

## 1.4.0 — 2026-11-24

فرز «الأكثر مشاهدة» (MOBILE-BE-SORT-VIEWS-20261124؛ الترحيل `20261124220000_sort_most_viewed`). إضافي: `search_listings(p_sort => 'MOST_VIEWED')` يرتب بـ`view_count` تنازليًا ثم المعرّف، والمؤشر `{views, id}`. بقية قيم الفرز كما هي (`NEWEST_PUBLISHED` باقية في الخادم دون استخدام في التطبيق).

## 1.3.1 — 2026-11-24

مشاهدة واحدة لكل شخص وعدّادات «إعلاناتي» (MOBILE-BE-VIEWS-UNIQUE-20261124). الترحيل `20261124210000_unique_views`.

- `record_listing_view(p_listing_id uuid, p_device_id uuid default null)`: **يستبدل التوقيع ذا المعامل الواحد** (الاستدعاء بمعامل واحد ما زال يعمل لكنه لا يحسب شيئًا للزائر). المشاهد هو الحساب إن كان داخلًا وإلا `p_device_id` (يولده العميل ويحفظه)؛ التكرار من المشاهد نفسه لا يزيد العدد؛ بلا هوية لا تحسب. جدول `listing_view_log` بلا وصول مباشر.
- `my_listings`: `view_count` و`favorite_count` في آخره.

## 1.3.0 — 2026-11-24

الموقع الدقيق للمزاد الحضوري وعدّادا المشاهدات والإعجابات (MOBILE-BE-AUCTION-GEO-20261124). إضافي؛ الحقول القديمة باقية. الترحيل `20261124200000_auction_location_stats`.

- `listing_versions.auction_lat` و`auction_lng` (numeric(9,6)، WGS84): يحفظان معًا أو يمسحان معًا، ويمسحان تلقائيًا عند غير المزاد الحضوري (مشغل). `save_listing_draft`: مفتاحا patch جديدان `auction_lat` (‎-90..90) و`auction_lng` (‎-180..180) بنوع number؛ `null` يمسح؛ إحداثي واحد دون الآخر أو خارج النطاق أو نص → `VALIDATION_FAILED`. `submit_listing` للمزاد يلزمه الإحداثيان وإلا `VALIDATION_FAILED` بالحقلين `auction_lat` و`auction_lng`. **أثر على النسخ المنشورة قبل الترحيل:** بلا إحداثيات؛ إعادة نشر أي تعديل لمزاد قديم تلزم المعلن بإضافتها. `start_listing_edit` ينسخ الإحداثيين.
- `listing_stats(listing_id, view_count, favorite_count)`: جدول بلا وصول مباشر. `favorite_count` يصونه مشغل على `favorites`؛ `view_count` تزيده الدالة الجديدة `record_listing_view(p_listing_id uuid) returns integer` (زائر ومستخدم؛ غير المنشور `NOT_FOUND`؛ مشاهدة المعلن لإعلانه لا تحسب). لا تمنع الخادم تكرار الاستدعاء المتعمد؛ العميل يستدعيها مرة لكل فتح للتفاصيل (قبول مؤقت، لا حد معدل).
- `public_listing_cards` و`public_listing_details` و`my_favorites` و`search_listings` (عنصر النتيجة) و`get_listing`: أربعة حقول في الآخر — `auction_lat` و`auction_lng` (فارغان لغير المزاد) و`view_count` و`favorite_count` (فارغان في `my_favorites` للإعلان غير المتاح). المسافة عن المستخدم يحسبها العميل من موقع جهازه.
- المخططات: `listing-draft-patch` و`listing-owner` و`public-listing-card` و`public-listing-details` و`my-favorite`؛ أمثلة الإعلان والبطاقة والتفاصيل والمفضلة والبحث؛ `rpc.yaml` بـ85 دالة؛ الأنواع المولدة.

## 1.2.0 — 2026-11-24

النشر المباشر دون اعتماد إداري (TEAM-DEC-013؛ MOBILE-BE-DIRECT-PUBLISH-20261124). **كاسر سلوكيًا بلا تغيير توقيع:** `submit_listing` يعيد إعلانًا منشورًا لا «قيد المراجعة». الترحيل `20261124100000_direct_publish` مطبق محليًا بانتظار الدفع.

- `submit_listing(p_listing_id, p_request_id)`: بكل الفحوص السابقة (اكتمال الحقول، الوسائط الجاهزة، رقم تواصل واحد على الأقل، مزاد بموعد مستقبلي، حد 5 إعلانات جديدة/24 ساعة عند أول إرسال، موافقة السياسات، بصمة المحتوى) ينشر ذريًا: `DRAFT` -> `PUBLISHED`؛ `PUBLISHED` بمسودة تعديل -> تسري النسخة الجديدة فورًا (يبقى الإعلان ظاهرًا ولا يرتفع ترتيبه ولا يتغير `first_published_at` ولا `last_published_at`)؛ `ARCHIVED` أو `REJECTED` (قديم) بعد `start_listing_edit` -> `PUBLISHED`. الرد نفسه (`listing` و`version` و`media`) بقيم جديدة: `listing.status = PUBLISHED`، `listing.published_version_id = listing.current_version_id`، `listing.first_published_at` و`last_published_at` و`next_bump_at` غير فارغة، `version.status = APPROVED` و`version.decided_at` غير فارغ. `HIDDEN` يرفع `INVALID_STATE` (لا يتجاوز المعلن الإخفاء الإداري، ولا يعدل مخفيًا).
- الحالتان `UNDER_REVIEW` و`REJECTED` ملغاتان للإعلانات الجديدة: تبقى قيمتاهما في `listing_status` (و`SUBMITTED` و`REJECTED` في `listing_version_status`) للتوافق دون إنتاج. قيد قاعدة يمنع `UNDER_REVIEW`؛ الموجود منه حُوِّل في الترحيل إلى `PUBLISHED` (أو `HIDDEN` لصاحب حساب معلق). `REJECTED` الموجود يبقى؛ `start_listing_edit` يعيده مسودة ثم الإرسال ينشر.
- إشعار `follow.new_listing`: يطلق عند النشر المباشر الأول بالشروط نفسها (لا تعديل ولا تجديد ولا مزاد ماضٍ ولا محظور). الحدثان `listing.approved` و`listing.rejected` لا يُنتجان بعد اليوم (بقيا في القوائم للتوافق)؛ `listing.hidden` و`listing.unhidden` باقيان بسبب الإخفاء.
- سجل `reviews`: النشر التلقائي صف بـ`decision = APPROVED` و`reason_text = 'AUTO_PUBLISH'` و`moderator_id` = معرف المعلن (لا قيمة جديدة في `review_decision`). لا صف في `audit_log`. `admin_stats.listings.approved` يعد هذه الصفوف (نشر مباشر)، و`under_review_now` يبقى 0.
- دالة جديدة `admin_list_listings(p_status, p_query, p_limit, p_after_changed_at, p_after_id)` (القدرة `listings.hide` أو `listings.review`): كل الإعلانات بتصفية بالحالة (`DRAFT|PUBLISHED|HIDDEN|ARCHIVED|REJECTED`) وبحث بالعنوان أو اسم المعلن أو `public_ref` أو معرف الإعلان، والأحدث تغيّرًا أولًا؛ العنصر يضم سبب الإخفاء الأخير للمخفي. `admin_get_listing_review` يعمل لأي حالة.
- مهملة (باقية بلا حذف): `admin_approve_listing_version` و`admin_reject_listing_version` ترفعان `INVALID_STATE` دائمًا (بعد فحص الدور؛ `NOT_FOUND` لإعلان غير موجود)، و`admin_review_queue` تعيد `[]`. رمز `VERSION_CHANGED` باق دون إنتاج.
- الملفات: `api/rpc.yaml` (84 دالة؛ ملاحظات `submit_listing` والمهملات و`admin_list_listings`)، `api/states.md`، `api/read-surface.md`، `api/events.json`، الأمثلة `listing-owner-submitted` و`admin-listing-review` (منشوران) و`admin-review-queue` (`[]`) و`admin-list-listings` (جديد) و`admin-unhidden-listing` (حل محل `admin-approved-listing`)، والأنواع المولدة. `enums.json` والمخططات بلا تغيير لأن القيم باقية. المثال `error-version-changed` ثابت (لم يعد الخادم ينتجه). أمثلة الإعلان عُدلت يدويًا ولم يعد توليدها من الخادم (`build_fixtures.mjs` محدّث للتدفق الجديد ولم يشغل).

## 1.1.0 — 2026-11-23

رقم واتساب مستقل عن رقم الاتصال (TEAM-DEC-012؛ MOBILE-BE-WA-20261123). إضافي: الحقول القديمة باقية. الترحيل `20261123180000_whatsapp_phone` مطبق محليًا بانتظار الدفع.

- `listing_versions.contact_whatsapp_phone` عمود جديد بالقيد نفسه (`+9665XXXXXXXX`). `contact_phone` صار رقم الاتصال فقط. العمودان `contact_call_enabled` و`contact_whatsapp_enabled` باقيان في الجدول والمخرجات بقيمة مشتقة بمشغل (اتصال = `contact_phone` غير فارغ؛ واتساب = `contact_whatsapp_phone` غير فارغ).
- `save_listing_draft`: مفتاح patch جديد `contact_whatsapp_phone` بالتنظيف والتحقق نفسيهما لرقم الاتصال؛ `null` يمسحه. مفتاحا `contact_call_enabled` و`contact_whatsapp_enabled` يقبلان ويحوَّلان إن لم يرد `contact_whatsapp_phone` في الطلب: واتساب=true ينسخ رقم الاتصال إلى رقم واتساب، واتساب=false يمسح رقم واتساب، اتصال=false يمسح رقم الاتصال. وقت الموافقة `contact_consent_at` يحفظه الخادم عند تغير أي من الرقمين ويمسح إن فرغا.
- `submit_listing`: يلزم أحد الرقمين على الأقل مع `contact_consent_at`؛ وإلا `VALIDATION_FAILED` بالحقلين `contact_phone` و`contact_whatsapp_phone` (حل محل `contact_channels`). قيد `listing_versions_complete_when_submitted` محدّث. نسخة التعديل (`start_listing_edit`) تنسخ الرقمين. بصمة المحتوى تتضمن رقم واتساب.
- `public_listing_details` و`get_listing` ومخرجات المالك (`listing_owner`) و`admin_get_listing_review`: العمود/المفتاح `contact_whatsapp_phone` (في آخر `public_listing_details`). **تغيير دلالي ينتبه له العميل:** `contact_phone` قد يكون `null` الآن (إعلان بواتساب فقط).
- ترحيل البيانات: `contact_whatsapp_enabled`=true نُسخ رقمه إلى `contact_whatsapp_phone`؛ `contact_call_enabled`=false فُرّغ `contact_phone`.
- المخططات: `listing-draft-patch` و`listing-owner` و`public-listing-details` (`contact_phone` يقبل null)؛ أمثلة `listing-detail` و`listing-owner-draft` و`listing-owner-submitted` و`listing-draft-patch` و`public-listing-details` و`admin-listing-review` بالحقل الجديد (رقم واتساب مختلف عن رقم الاتصال)؛ `rpc.yaml` (ملاحظتا `save_listing_draft` و`submit_listing`) و`read-surface.md`؛ الأنواع المولدة.

## 1.0.0 — 2026-11-24

الإصدار المستقر الأول (MOBILE-CON-401): سطح المرحلة M4 — التقييمات وإحصاءات الإدارة — فوق 0.1.0 إلى 0.3.0. التغييرات إضافية؛ رُفع الإصدار الرئيسي لأن كامل سطح الجوال صار مغطى ومختبرًا. الترحيلان `ratings` و`admin_stats` منشوران على مشروع التطوير.

- MOBILE-BE-401، `ratings`: `get_rating_eligibility(p_seller_id)` و`submit_rating(p_seller_id, p_score, p_body, p_declaration, p_request_id)` و`edit_rating` و`reply_to_rating` و`appeal_rating`؛ الإدارة `admin_hide_rating` و`admin_unhide_rating` و`admin_decide_rating_appeal` (القدرة `ratings.moderate`). الأهلية: ليس المعلن نفسه، وتبادل الطرفان الرسائل في محادثة، ولا حظر؛ إقرار بتجربة تعامل (لا «شراء موثق»)؛ تقييم واحد لكل معلن (`RATING_EXISTS`)؛ المقيّم يعدّل تقييمه الظاهر وتحفظ الصيغة السابقة؛ الرد لا يغير الدرجة؛ الاعتراض واحد ولا يخفي التقييم، وقبوله بقرار إداري يخفيه بسبب `RATING_HIDE`؛ المتوسط والعدد من الظاهر فقط. views ‏`public_ratings` و`my_received_ratings`، والعمودان `rating_avg` و`rating_count` في آخر `public_profiles`. هدف بلاغ جديد `RATING` في `submit_report`. رمزا الخطأ `RATING_NOT_ELIGIBLE` و`RATING_EXISTS`؛ أحداث `rating.received` و`rating.replied` و`rating.appeal_decided`؛ سبب إشراف `UNFAIR_RATING`.
- MOBILE-BE-402، `admin_stats`: `admin_stats(p_from, p_to)` (القدرة `stats.read` للمدير): أعداد تجميعية للفترة دون نصوص أو معرفات أشخاص.
- MOBILE-CON-401: مخططات `public-rating` و`my-received-rating` و`rating-eligibility` و`admin-stats` وتوسيع `notification`؛ أمثلة جديدة من الخادم؛ `rpc.yaml` بـ83 دالة؛ الأنواع المولدة؛ `errors.json` و`events.json` و`read-surface.md`.

## 0.3.0 — 2026-11-23

سطح المرحلة M3 (إضافي؛ لا تغيير كاسر): المحادثات والحظر والردود العامة والبلاغات والمتابعات وتفضيلات الإشعارات وأجهزة الدفع. الترحيلات من `conversations` إلى `push` منشورة على مشروع التطوير. دالة Edge ‏`push-dispatch` مكتوبة وغير منشورة (تنتظر مشروع Firebase، INT-006).

- MOBILE-BE-301، `conversations`: الجداول `conversations` و`messages` (قراءة الطرفين فقط؛ `messages` ضمن نشر Realtime)، وview ‏`my_conversations`؛ الدوال `start_conversation(p_listing_id)` و`send_message(p_conversation_id, p_body, p_request_id)` و`mark_conversation_read` و`set_conversation_muted`. محادثة لكل إعلان وطرفين؛ لا محادثة مع النفس (`CANNOT_MESSAGE_SELF`)؛ بعد إخفاء الإعلان أو تعليق طرف أو الحظر `CONVERSATION_READ_ONLY` والسجل يبقى مقروءًا ومحتوى الإعلان المحجوب لا يظهر. حدود المعدل 20 رسالة/دقيقة و5 محادثات جديدة/ساعة من الإعدادات. إشعار `message.received` واحد لرسائل غير مقروءة دون نصها.
- MOBILE-BE-302، `blocks_comments`: `block_user` و`unblock_user` وview ‏`my_blocks`؛ الردود `post_comment(p_listing_id, p_body, p_request_id, p_parent_id)` و`edit_comment` و`delete_comment` و`set_comments_closed` وview ‏`public_comments` (المخفي والمحذوف بلا نص)، وعمود `comments_closed` في `public_listing_details`؛ الإشراف `admin_hide_comment` و`admin_unhide_comment` (القدرة `comments.moderate`) بإجراء إشراف جديد `COMMENT_HIDE` وسبب `SPAM`؛ `admin_upsert_moderation_reason` يقبل الإجراء الجديد. رمز الخطأ `COMMENTS_CLOSED`. إشعارا `comment.created` و`comment.replied`.
- MOBILE-BE-303، `reports`: `submit_report(p_target_type, p_target_id, p_reason, p_description, p_request_id)` و`get_report_status`؛ الإدارة `admin_assign_report` و`admin_set_report_status` و`admin_close_report` (القدرة `reports.handle`) و`admin_get_report_evidence` (القدرة `evidence.read`، بتسجيل الاطلاع في `report_evidence_access`)؛ جدولا `reports` و`report_evidence_access` للموظف بحسب القدرة. بلاغ مفتوح واحد لكل مبلغ وهدف؛ 10 بلاغات/يوم؛ إشعار `report.closed` للمبلغ بالرد دون الملاحظة الداخلية.
- MOBILE-BE-304، `follows`: `save_search(p_filters, p_name)` و`delete_saved_search` و`follow_seller` و`unfollow_seller` وviews ‏`my_saved_searches` و`my_follows`؛ رمز الخطأ `FOLLOW_LIMIT_REACHED` (20 بحثًا و100 معلن). إشعار `follow.new_listing` عند أول نشر معتمد فقط (لا تجديد ولا إعادة إظهار ولا تعديل)، واحد لكل مستخدم وإعلان، ولا يرسل للمحظور ولا لمزاد مضى موعده.
- MOBILE-BE-305، `push`: `set_notification_preference(p_category, p_push_enabled)` و`register_device_token(p_token, p_platform)` و`unregister_device_token` وview ‏`my_notification_preferences`؛ دوال المرسل `claim_push_batch` و`complete_push` لدور الخدمة فقط. إيقاف فئة يوقف الدفع وحده ويبقى الإشعار في المركز؛ انتقال الرمز لمستخدم آخر ينقل ملكيته؛ حمولة الدفع من نوع الحدث دون نص خاص.
- MOBILE-CON-301: مخططات `my-conversation` و`message` و`public-comment` و`report-status` و`my-saved-search` و`my-follow` وتوسيع `notification`؛ أمثلة جديدة من الخادم؛ `rpc.yaml` بـ74 دالة؛ الأنواع المولدة؛ `errors.json` و`events.json` و`read-surface.md`.

## 0.2.0 — 2026-11-23

سطح المرحلة M2 (إضافي بالكامل؛ لا تغيير كاسر): البحث والتصفح والتفاصيل والمفضلة ومعرف المشاركة. الترحيلان `search` و`favorites_share` مطبقان محليًا بانتظار الدفع.

- MOBILE-BE-201، الترحيل `search`: الدالة `search_listings(p_query, p_region_id, p_city_id, p_breed_id, p_sex, p_offer_type, p_age_min, p_age_max, p_price_min, p_price_max, p_owner_id, p_sort, p_limit, p_cursor)` للزائر والمستخدم؛ الرد `{items, next_cursor}`. الفرز `NEWEST_VISIBLE` (افتراضي) و`NEWEST_PUBLISHED` و`PRICE_ASC` و`PRICE_DESC`؛ الحد 1 إلى 50 والافتراضي 20؛ المؤشر keyset يمرر كما هو. المزاد الماضي خارج النتائج؛ نطاق السعر يستبعد المزاد؛ الفرز بالسعر يضع المزاد أخيرًا؛ النطاقات المعكوسة أو السالبة والمدينة التي لا تتبع المنطقة ومدخل غير معروف يرفض بـ`VALIDATION_FAILED` مع أسماء المعاملات. نص البحث حرفي في العنوان (لا تطبيع للهمزات والتشكيل بعد). عمود جديد `public_ref` (معرف عام من ثمانية أحرف) في `listings` و`public_listing_cards` و`public_listing_details` (أضيف في آخر الأعمدة). الدالة `resolve_listing_ref(p_ref)` تعيد معرف إعلان منشور أو `NOT_FOUND`.
- MOBILE-BE-202، الترحيل `favorites_share`: جدول `favorites` وview ‏`my_favorites` (غير المنشور `available=false` بلا محتوى)؛ الدالتان `add_favorite(p_listing_id)` و`remove_favorite(p_listing_id)` (آمنتان عند التكرار)؛ والدالة `get_listing(p_listing_id)` ترد `{listing, media, is_favorite}` أو `NOT_FOUND` لكل غير منشور. لا رموز أخطاء جديدة.
- MOBILE-CON-201: مخططات `search-result` و`listing-detail` و`my-favorite` وإضافة `public_ref` إلى مخططي البطاقة والتفاصيل؛ أمثلة `search-result` و`listing-detail` و`favorite-added` و`my-favorite` و`favorite-removed` و`error-not-found` و`error-search-validation`؛ `rpc.yaml` بـ47 دالة؛ الأنواع المولدة. حالة الدفع: لم يدفع الترحيلان إلى مشروع التطوير.

## 0.1.0 — 2026-11-23

أول إصدار للعقد (MOBILE-CON-101): سطح المرحلة M1 — الحسابات والسياسات، الإعلانات ووسائطها، دوال الإدارة (الموجة W1)، القراءة العامة، والإشعارات الأساسية. القيود التالية سجلت أثناء البناء وتبقى للتتبع.

- MOBILE-CON-101: `api/rpc.yaml` (42 دالة، مولد من القاعدة)، `api/read-surface.md`، `api/states.md`، `api/storage.md`، `api/events.json`، ثمانية مخططات في `schemas/`، 24 مثالًا في `fixtures/` من ردود الخادم الفعلية، و`generated/database.types.ts`. أدوات التوليد في `tools/`. حالة مشروع التطوير عند الإصدار: الترحيلات حتى `settings_lookup_admin_rpcs` والدالة `media-finalize` منشورة؛ الترحيلان `public_surface` و`notifications_core` محليان بانتظار الدفع، فالـviews العامة و`my_listings` و`notifications` غير متاحة على السحابة بعد.

- MOBILE-BE-101 (2026-11-22)، الترحيلان `baseline_security` و`enums`: إضافة `api/enums.json` بتسعة enums. الترحيلان مطبقان محليًا فقط ولم يدفعا إلى مشروع التطوير السحابي؛ `VERSION` يبقى `0.0.0` ولا يعد ما هنا عقدًا منشورًا بعد.
- صيغة الخطأ: الرمز الثابت في `message` والتفاصيل JSON في `details` بحالة SQL ‏`P0001`. قائمة الرموز تضاف في `api/errors.json` مع الدوال التي ترفعها.
- MOBILE-BE-101 (2026-11-22، تحديث): دفعت الترحيلات `baseline_security` و`enums` و`service_role_defaults` إلى مشروع التطوير السحابي. `VERSION` يبقى `0.0.0`.
- MOBILE-BE-102 (2026-11-22)، الترحيلان `lookups` و`settings`: الدالة `get_published_settings()` للزائر والمستخدم (تعيد `version` و`published_at` و`settings` و`lookups` بمفاتيح `regions` و`cities` و`breeds`)، وقراءة الجداول `regions` و`cities` و`breeds` للقيم الفعالة فقط. إضافة `api/errors.json` بالرموز `VALIDATION_FAILED` و`BELOW_HARD_MINIMUM` و`APPEND_ONLY` و`INTERNAL_ERROR`. مطبقان محليًا فقط؛ توثيق الدالة في `api/rpc.yaml` ومخطط `published-settings` يصدران مع 0.1.0.
- MOBILE-BE-102 (2026-11-22، تحديث): دفع الترحيلان `lookups` و`settings` إلى مشروع التطوير السحابي.
- MOBILE-BE-103 (2026-11-22)، الترحيل `profiles_policies`، مدفوع إلى مشروع التطوير: enum جديد `policy_kind`؛ الدوال `get_current_policies()` (زائر ومستخدم)، `get_my_account()`، `update_my_profile(p_display_name, p_region_id)`، `accept_policies(p_document_ids)` (مستخدم)؛ قراءة المالك لصفه في `profiles` و`policy_consents`؛ رموز الأخطاء `AUTH_REQUIRED` و`FORBIDDEN` و`ACCOUNT_SUSPENDED` و`PROFILE_INCOMPLETE` و`POLICIES_NOT_ACCEPTED`. نصوص الشروط والخصوصية مؤقتة (`is_placeholder`).
- MOBILE-BE-104 (2026-11-22)، الترحيل `staff_audit`، مدفوع إلى مشروع التطوير: الدوال `admin_whoami()`، `admin_grant_role(p_user_id, p_role, p_capabilities)`، `admin_revoke_role(p_user_id, p_reason)`، `has_staff_capability(p_capability)`؛ قراءة الموظف بحسب القدرة لـ`admin_roles` (`staff.manage`، ولكل موظف صفه) و`audit_log` (`audit.read`) و`settings_versions` و`platform_settings` (`settings.manage`) والقيم المعطلة في القوائم (`lookups.manage`) و`profiles` (`accounts.manage`)؛ رموز الأخطاء `MFA_REQUIRED` و`INVALID_STATE` و`CANNOT_MODIFY_SELF` و`LAST_ADMIN`. القدرات `staff.manage` و`audit.read` و`stats.read` للمدير وحده.
- MOBILE-BE-105 (2026-11-22)، الترحيلان `listings_core` و`storage`، مدفوعان إلى مشروع التطوير: enum جديد `review_decision`؛ جداول `listings` و`listing_versions` و`media` و`reviews` و`listing_bumps` و`moderation_reasons` بقراءة المالك لصفوفه والموظف بحسب قدرته (لا قراءة للزائر؛ القراءة العامة تصدر مع ترحيل `public_surface`)؛ عمودا سبب التعليق في `profiles`؛ buckets خاصان `listing-images` و`listing-videos` بمسار `{owner}/{listing}/{media}.{ext}`؛ الدالة `storage_object_is_public(p_bucket, p_name)`؛ رمز الخطأ `VERSION_IMMUTABLE`. لا دوال كتابة للإعلانات بعد.
- MOBILE-BE-106 (2026-11-22)، الترحيل `listing_owner_rpcs`، **مطبق محليًا فقط ولم يدفع إلى مشروع التطوير**: دوال المعلن `create_listing_draft(p_request_id)`، `save_listing_draft(p_listing_id, p_patch)`، `add_listing_media(p_listing_id, p_kind, p_mime_type, p_size_bytes)`، `remove_listing_media(p_media_id)`، `arrange_listing_media(p_listing_id, p_media_ids, p_cover_id)`، `submit_listing(p_listing_id, p_request_id)`، `start_listing_edit`، `discard_listing_edit`، `archive_listing`، `delete_listing`، `bump_listing`؛ ودالة الخادم `finalize_listing_media` (لـ`service_role` فقط). رد الدوال: `listing` و`version` و`media`. رموز الأخطاء `NOT_FOUND` و`DRAFT_LIMIT_REACHED` و`MEDIA_LIMIT_REACHED` و`MEDIA_NOT_READY` و`VIDEO_DISABLED` و`RATE_LIMITED` و`BUMP_TOO_EARLY` و`AUCTION_TIME_PASSED`.
- MOBILE-BE-107 (2026-11-22)، الترحيل `listing_admin_rpcs`، **مطبق محليًا فقط ولم يدفع إلى مشروع التطوير**: `admin_review_queue(p_limit, p_after_changed_at, p_after_id)`، `admin_get_listing_review(p_listing_id)`، `admin_approve_listing_version(p_listing_id, p_version_id, p_content_hash)`، `admin_reject_listing_version(..., p_reason_code, p_reason_text)`، `admin_hide_listing(p_listing_id, p_reason_code, p_reason_text)`، `admin_unhide_listing(p_listing_id, p_note)`، `admin_get_account(p_user_id)`، `admin_suspend_account(p_user_id, p_reason_code, p_reason_text)`، `admin_reactivate_account(p_user_id, p_note)`. رمزا الخطأ `VERSION_CHANGED` و`REASON_REQUIRED`.
- MOBILE-BE-106 وMOBILE-BE-107 (2026-11-23، تحديث): دفع الترحيلان `listing_owner_rpcs` و`listing_admin_rpcs` إلى مشروع التطوير.
- MOBILE-BE-108 (2026-11-23)، الترحيل `settings_lookup_admin_rpcs`، **مطبق محليًا وينتظر الدفع**: `admin_upsert_region(p_id, p_name_ar, p_sort_order)`، `admin_upsert_city(p_id, p_region_id, p_name_ar, p_sort_order)`، `admin_upsert_breed(p_id, p_name_ar, p_requires_note, p_sort_order)`، `admin_upsert_moderation_reason(p_code, p_label_ar, p_applies_to, p_requires_note, p_sort_order)`، `admin_set_lookup_active(p_kind, p_id, p_is_active)`، `admin_reorder_lookup(p_kind, p_ids)` (القدرة `lookups.manage`)؛ `admin_get_settings()`، `admin_update_settings_draft(p_content)`، `admin_publish_settings(p_note)`، `admin_rollback_settings(p_version, p_note)` (القدرة `settings.manage`). `p_kind`: ‏`region` أو `city` أو `breed` أو `moderation_reason`. لا رموز أخطاء جديدة.
- MOBILE-BE-108 (2026-11-23، تحديث): دفع الترحيل `settings_lookup_admin_rpcs` إلى مشروع التطوير.
- MOBILE-BE-109 (2026-11-23)، الترحيلان `public_surface` و`notifications_core`، **مطبقان محليًا وينتظران الدفع**: views القراءة العامة للزائر والمستخدم `public_profiles` و`public_listing_cards` و`public_listing_details` و`public_listing_media` (إعلانات منشورة فقط من نسختها المعتمدة)، وview ‏`my_listings` لصاحب الجلسة مع سبب الرفض أو الإخفاء و`next_bump_at`؛ جدول `notifications` بقراءة المستلم لصفوفه، والدالة `mark_notifications_read(p_ids)`. أحداث الإشعارات: `listing.approved`، `listing.rejected`، `listing.hidden`، `listing.unhidden` (الفئة `LISTING_STATUS`)، و`account.suspended`، `account.reactivated` (الفئة `ACCOUNT`). حمولة إشعار الإعلان: `listing_id`، `title`، `decision`، `reason_code`، `reason_label_ar`، `reason_text`. لا رموز أخطاء جديدة.
- MOBILE-BE-110 (2026-11-23)، دالة Edge ‏`media-finalize`، منشورة على مشروع التطوير: `POST /functions/v1/media-finalize` بجسم `{"media_id"}` وجلسة المستخدم؛ الرد `{media_id, status, failure_reason}` أو `{code, details}`. رموز جديدة `MEDIA_NOT_UPLOADED` و`MEDIA_PROCESSING_FAILED` و`METHOD_NOT_ALLOWED`، وقائمة `media_failure_reasons` في `api/errors.json`.
- MOBILE-BE-109 (2026-11-23، تحديث): دفع الترحيلان `public_surface` و`notifications_core` إلى مشروع التطوير. سطح العقد 0.1.0 كله منشور هناك.

## 0.0.0 — 2026-11-22

- MOBILE-ENV-001: إنشاء هيكل المجلد وقواعد التغيير. لا عقد منشور بعد.
