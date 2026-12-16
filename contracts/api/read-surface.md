# سطح القراءة

ما يقرؤه كل دور عبر PostgREST (`/rest/v1/<relation>`). لا كتابة مباشرة لأي دور عميل على أي جدول؛ الكتابة عبر دوال `rpc.yaml`. الأعمدة الدقيقة وأنواعها في `generated/database.types.ts`، وأعمدة الـviews مثبتة باختبار pgTAP.

## الزائر والمستخدم

| العلاقة | ما تعرضه |
|---|---|
| `regions`، `cities`، `breeds` | القيم الفعالة فقط |
| `public_listing_cards` | بطاقات الإعلانات المنشورة من نسختها المعتمدة، ومنها (1.3.0) `auction_lat` و`auction_lng` لموقع المزاد الحضوري و`view_count` و`favorite_count` |
| `public_listing_details` | تفاصيل الإعلان المنشور، ومنها رقما الاتصال وواتساب المنشوران (`contact_phone` و`contact_whatsapp_phone`) |
| `public_listing_media` | الوسائط الجاهزة للنسخة المعتمدة لإعلان منشور |
| `public_ratings` | التقييمات الظاهرة وردود المعلنين؛ المخفي لا يظهر |
| `public_comments` | ردود إعلان منشور؛ `state` المخفي والمحذوف بلا نص |
| `public_profiles` | اسم العرض والمنطقة وتاريخ الانضمام وعدد الإعلانات المنشورة ومتوسط التقييم الظاهر وعدده (`rating_avg`، `rating_count`) |

- إعلان غير منشور (مسودة، مخفي، مؤرشف، أو مرفوض/قيد مراجعة قديم) لا يعيد صفًا حتى بطلب مباشر بمعرفه؛ يعرض العميل «الإعلان غير متاح» دون سبب.
- الترتيب الافتراضي للبطاقات: `visibility_updated_at` تنازليًا ثم `listing_id`. البحث والمرشحات والفرز والتصفح على دفعات عبر الدالة `search_listings` (من 0.2.0)؛ والتفاصيل مع الوسائط وحالة المفضلة عبر `get_listing`؛ وترجمة `public_ref` في رابط المشاركة عبر `resolve_listing_ref`. `public_ref` عمود في `public_listing_cards` و`public_listing_details` (من 0.2.0).
- لا هاتف دخول في أي علاقة عامة. لكل إعلان رقمان مستقلان اختياريان أدخلهما المعلن (1.1.0، TEAM-DEC-012): `contact_phone` رقم الاتصال و`contact_whatsapp_phone` رقم واتساب، ويلزم أحدهما على الأقل؛ أيهما فارغ فقناته غير متاحة. `contact_call_enabled` و`contact_whatsapp_enabled` باقيان للتوافق بقيمة مشتقة (رقمها غير فارغ). `contact_phone` صار يقبل الفراغ في `public_listing_details` وفي `get_listing`.
- الإعدادات والقوائم مجتمعة من `get_published_settings()`، ونصوص السياسات من `get_current_policies()`.
- منذ 1.10.0: السياسات المنشورة الست من `get_public_policies()` (دون المحتوى) و`get_public_policy(p_slug)` (المحتوى المنسق وفق `api/policy-content.md`)، وبيانات المنشأة المعبأة من `get_business_profile()`، وما يعرض قبل الدفع من `get_payment_terms()`. `get_current_policies()` يبقى على الشروط والخصوصية كما كان. المسودات والإصدارات المجدولة قبل سريانها والمؤرشفة لا تظهر لأي دور عميل.
- الدعايات التجارية (1.6.0) لا تقرأ من جدول: `list_active_promotions(p_placement, p_region_id)` تعيد الجارية مع `feed_interval` و`enabled`، و`record_promotion_event` تسجل الظهور والنقر.

## المستخدم المسجل (صفوفه فقط)

| العلاقة | ما تعرضه |
|---|---|
| `my_conversations` | محادثاته مع آخر رسالة وغير المقروء و`writable` و`listing_available` (محتوى الإعلان المحجوب فارغ) |
| `conversations`، `messages` | محادثاته ورسائلها (طرفا المحادثة فقط، وتنشر `messages` عبر Realtime) |
| `my_blocks` / `user_blocks` | من حظرهم |
| `my_saved_searches`، `saved_searches` | عمليات بحثه المحفوظة |
| `my_follows`، `follows` | معلنوه المتابَعون |
| `my_notification_preferences`، `notification_preferences` | تفضيلات الدفع لكل فئة (الافتراضي مفعل) |
| `my_received_ratings` | تقييماته كمعلن بحالتها (ومنها المخفي) وردّه واعتراضه |
| `my_favorites` | مفضلته بالأحدث حفظًا؛ `available=false` للإعلان الذي لم يعد منشورًا وبقية أعمدته فارغة |
| `favorites` | صفوف مفضلته (معرف الإعلان وتاريخ الحفظ) |
| `my_listings` | إعلاناته بكل حالاتها من نسختها الحالية، مع سبب الإخفاء (أو الرفض القديم) و`next_bump_at`؛ منذ 1.2.0 تنشر الإعلانات عند الإرسال فلا `UNDER_REVIEW` |
| `profiles` | صفه |
| `policy_consents` | موافقاته (منذ 1.10.0 بالأعمدة `id` و`context` و`channel` و`listing_id` و`quoted_amount_halalas` و`quoted_period_days`) |
| `listings`، `listing_versions`، `media` | إعلاناته غير المحذوفة ونسخها ووسائطها |
| `listing_bumps` | تجديداته |
| `notifications` | إشعاراته |
| `moderation_reasons` | الأسباب الفعالة (تسميات) |

## الموظف (جلسة `aal2`، بحسب القدرة)

| القدرة | العلاقات |
|---|---|
| `listings.review` | `listings`، `listing_versions`، `media`، `reviews`، `listing_bumps` |
| `listings.hide` | `listings`، `listing_versions`، `media`، `reviews` |
| `accounts.manage` | `profiles` |
| `lookups.manage` | القيم المعطلة في `regions` و`cities` و`breeds` و`moderation_reasons` |
| `settings.manage` | `settings_versions`، `platform_settings` |
| `staff.manage` | `admin_roles` (ولكل موظف صفه) |
| `audit.read` | `audit_log`، `report_evidence_access` |
| `reports.handle` | `reports` |
| `ratings.moderate` | `seller_ratings`، `seller_rating_history`، `rating_replies`، `rating_appeals` |

الدعايات (`promotions.manage`، 1.6.0) لا تقرأ من جدول مباشرة؛ عبر `admin_list_promotions` و`admin_get_promotion` و`admin_get_promotion_settings`.

المدفوعات والاشتراكات (1.8.0) لا تقرأ من جدول مباشرة؛ عبر `admin_list_payments` و`admin_payment_stats` (`payments.read`)، و`admin_get_payment_settings` (`payments.read` أو `settings.manage`)، و`admin_get_listing_subscription` (`payments.read` أو `listings.review` أو `listings.hide`؛ الدفعات لـ`payments.read` وحدها).

السياسات والمستندات القانونية (1.10.0) لا تقرأ من جدول مباشرة؛ عبر `admin_list_policies` و`admin_get_policy` و`admin_list_policy_versions` و`admin_get_policy_version` و`admin_get_business_profile` (`policies.view` أو `policies.edit` أو `policies.publish`؛ والقائمة أيضًا لـ`policies.consents.read`)، و`admin_policy_consent_stats` و`admin_list_policy_consents` (`policies.consents.read`؛ بلا أرقام هواتف).

`cities` يضم منذ 1.8.0 العمودين الاختياريين `lat` و`lng` (null لمدينة بلا إحداثيات)، في قراءة الجدول وفي `get_published_settings`.

هاتف دخول المستخدم لا يقرأ من جدول؛ تعيده `admin_get_account` لمن يملك `accounts.manage`. جلسة موظف دون `aal2` لا تقرأ شيئًا من هذه القراءات الإدارية.

## مغلق أمام كل أدوار العميل

`policy_documents`، `notification_outbox`، `comments` (القراءة العامة عبر `public_comments`)، `device_tokens`، `promotions` و`promotion_settings` و`promotion_event_log` (1.6.0، عبر الدوال فقط)، `payment_settings` و`listing_payments` و`listing_subscriptions` (1.7.0، عبر الدوال فقط)، `policies` و`policy_drafts` و`business_profile` (1.10.0، عبر الدوال فقط)، ومخطط `private` كله.
