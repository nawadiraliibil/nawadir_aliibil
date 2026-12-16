-- ADMIN-POLICIES-20261216 — الترحيلان 34 policy_kinds و35 policy_management
-- لا يفترض قاعدة فارغة: يعتمد على وجود نصي الشروط والخصوصية المؤقتين (الإصدار 1) كما في
-- الترحيل 05، ويضبط إعدادات الدفع صراحة. كل شيء يتراجع في نهاية المعاملة.
begin;

create extension if not exists pgtap with schema extensions;

select plan(124);

-- مستخدمان بحساب هاتف، ومدير، وموظفون بقدرات السياسات، ومشرف إعدادات، ومشرف بلا قدرة.
insert into auth.users (id, instance_id, aud, role, phone) values
  ('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', '966599990031'),
  ('00000000-0000-0000-0000-0000000000d2', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', '966599990032');
insert into auth.users (id, instance_id, aud, role, email) values
  ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pol-admin@example.test'),
  ('00000000-0000-0000-0000-0000000000e2', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pol-viewer@example.test'),
  ('00000000-0000-0000-0000-0000000000e3', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pol-editor@example.test'),
  ('00000000-0000-0000-0000-0000000000e4', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pol-publisher@example.test'),
  ('00000000-0000-0000-0000-0000000000e5', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pol-consents@example.test'),
  ('00000000-0000-0000-0000-0000000000e6', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pol-settings@example.test'),
  ('00000000-0000-0000-0000-0000000000e7', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pol-other@example.test');
insert into public.admin_roles (user_id, role, capabilities) values
  ('00000000-0000-0000-0000-0000000000e1', 'ADMIN', array[]::text[]),
  ('00000000-0000-0000-0000-0000000000e2', 'MODERATOR', array['policies.view']),
  ('00000000-0000-0000-0000-0000000000e3', 'MODERATOR', array['policies.edit']),
  ('00000000-0000-0000-0000-0000000000e4', 'MODERATOR', array['policies.publish']),
  ('00000000-0000-0000-0000-0000000000e5', 'MODERATOR', array['policies.consents.read']),
  ('00000000-0000-0000-0000-0000000000e6', 'MODERATOR', array['settings.manage']),
  ('00000000-0000-0000-0000-0000000000e7', 'MODERATOR', array['reports.handle']);

-- استقلال عن حالة القاعدة المشتركة: مسودات السياسات وبيانات المنشأة الاختيارية قد تُعبأ
-- في بيئة التطوير؛ تصفيرها هنا يتراجع مع المعاملة.
delete from public.policy_drafts;
update public.business_profile set legal_name = null, trade_name = null, cr_number = null,
  unified_number = null, vat_number = null, national_address = null where id;

create function pg_temp.login(p_user uuid, p_aal text) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
$$;

-- رمز الخطأ وتفاصيله من استدعاء.
create function pg_temp.err(p_sql text) returns jsonb language plpgsql as $$
declare
  v_detail text;
begin
  execute p_sql;
  return null;
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return jsonb_build_object('code', sqlerrm, 'details', coalesce(nullif(v_detail, '')::jsonb, '{}'::jsonb));
end;
$$;

-- نص صالح للنشر بعنوان رئيسي وفرعي وقائمتين ورابط وعريض.
create function pg_temp.body(p_tag text) returns text language sql as $$
  select E'## مقدمة ' || p_tag || E'\n\nهذه **سياسة اختبار** لمنصة نوادر الإبل.\n\n'
    || E'### تفاصيل\n\n- بند أول\n- بند ثان\n\n1. خطوة أولى\n2. خطوة ثانية\n\n'
    || E'للتواصل: [البريد](mailto:info@example.test) و[الموقع](https://example.test/a).';
$$;

------------------------------------------------------------------------------
-- البنية والتوافق مع الإصدارات السابقة
------------------------------------------------------------------------------

select ok(array['policies.view', 'policies.edit', 'policies.publish', 'policies.consents.read']
  <@ private.all_capabilities(), 'قدرات السياسات الأربع معرفة');
select ok(array['payments.read', 'promotions.manage'] <@ private.all_capabilities(), 'القدرات السابقة باقية');
select is((select count(*)::int from public.policies), 6, 'ست سياسات مسجلة');
select is(
  (select array_agg(slug order by sort_order) from public.policies),
  array['terms', 'privacy', 'refund-policy', 'advertising-policy', 'contact', 'account-deletion'],
  'المسارات العامة الثابتة بالترتيب');
select is(
  (select array_agg(distinct d ->> 'kind' order by d ->> 'kind') from jsonb_array_elements(public.get_current_policies()) d),
  array['PRIVACY', 'TERMS'],
  'get_current_policies يبقى على الشروط والخصوصية (العقد السابق)');
select is(
  (select array_agg(k order by k) from jsonb_object_keys(public.get_current_policies() -> 0) k),
  array['body', 'id', 'is_placeholder', 'kind', 'published_at', 'title', 'version'],
  'بالمفاتيح نفسها');

------------------------------------------------------------------------------
-- الصلاحيات
------------------------------------------------------------------------------

select set_config('request.jwt.claims', '', true);
set local role anon;
select throws_ok($$select public.admin_list_policies()$$, '42501', null, 'الزائر لا يستدعي دوال السياسات الإدارية');
select throws_ok($$select public.accept_payment_policies(gen_random_uuid(), array[1], 2300, 30)$$, '42501', null,
  'ولا موافقة الدفع');
select lives_ok($$select public.get_public_policies()$$, 'الزائر يقرأ مركز السياسات');
select lives_ok($$select public.get_business_profile()$$, 'وبيانات المنشأة');
select lives_ok($$select public.get_payment_terms()$$, 'وشروط الدفع');
select is(public.get_public_policy('terms') ->> 'kind', 'TERMS', 'وسياسة منشورة بمسارها');
select throws_ok($$select * from public.policy_drafts$$, '42501', null, 'لا قراءة مباشرة للمسودات');
reset role;

select pg_temp.login('00000000-0000-0000-0000-0000000000d1', 'aal1');
set local role authenticated;
select throws_ok($$select * from public.policies$$, '42501', null, 'المستخدم لا يقرأ جدول السياسات مباشرة');
select throws_ok($$select * from public.business_profile$$, '42501', null, 'ولا بيانات المنشأة مباشرة');
reset role;
select is(pg_temp.err('select public.admin_list_policies()') ->> 'code', 'FORBIDDEN', 'المستخدم العادي ممنوع');
select pg_temp.login('00000000-0000-0000-0000-0000000000e2', 'aal1');
select is(pg_temp.err('select public.admin_list_policies()') ->> 'code', 'MFA_REQUIRED', 'الموظف دون aal2 يحتاج التحقق الثنائي');
select pg_temp.login('00000000-0000-0000-0000-0000000000e7', 'aal2');
select is(pg_temp.err('select public.admin_list_policies()') ->> 'code', 'FORBIDDEN', 'مشرف بلا قدرة سياسات ممنوع');
select pg_temp.login('00000000-0000-0000-0000-0000000000e2', 'aal2');
select is(jsonb_array_length(public.admin_list_policies()), 6, 'صاحب policies.view يرى السياسات الست');
select is(public.admin_get_policy('TERMS') ->> 'public_path', '/terms', 'وتفاصيل سياسة بمسارها العام');
select is(pg_temp.err($$select public.admin_get_policy('NOPE')$$) ->> 'code', 'NOT_FOUND', 'نوع مجهول = NOT_FOUND');
select is(pg_temp.err($$select public.admin_save_policy_draft('ADVERTISING', 'سياسة الإعلانات', 'نص طويل بما يكفي للاختبار هنا')$$) ->> 'code',
  'FORBIDDEN', 'الاطلاع لا يسمح بالتحرير');

------------------------------------------------------------------------------
-- المسودات: الحفظ والتحقق والقفل التفاؤلي
------------------------------------------------------------------------------

select pg_temp.login('00000000-0000-0000-0000-0000000000e3', 'aal2');
select is(
  (public.admin_save_policy_draft('ADVERTISING', 'سياسة نشر الإعلانات', pg_temp.body('أ'))) ->> 'lock_version',
  '1', 'المحرر ينشئ مسودة بقفل 1');
select is(
  pg_temp.err($$select public.admin_save_policy_draft('ADVERTISING', 'سياسة نشر الإعلانات', 'نص جديد طويل بما يكفي للاختبار')$$) ->> 'code',
  'VERSION_CHANGED', 'حفظ دون القفل الحالي يرفض (منع الكتابة فوق تعديل آخر)');
select is(
  pg_temp.err($$select public.admin_save_policy_draft('ADVERTISING', 'سياسة نشر الإعلانات', 'نص جديد طويل بما يكفي للاختبار', p_expected_lock_version => 7)$$) -> 'details' ->> 'current_lock_version',
  '1', 'وخطأ التعارض يذكر القفل الحالي');
select is(
  (public.admin_save_policy_draft('ADVERTISING', 'سياسة نشر الإعلانات', pg_temp.body('ب') || E'\n\n[[يُستكمل: اسم المنشأة]]',
    p_expected_lock_version => 1)) ->> 'lock_version',
  '2', 'الحفظ بالقفل الصحيح يزيده');
select is(
  (public.admin_get_policy('ADVERTISING') -> 'draft' ->> 'unresolved_placeholders')::boolean, true,
  'المسودة تبين علامات الاستكمال');
select is(
  pg_temp.err($$select public.admin_save_policy_draft('ADVERTISING', 'عنوان', 'نص <script>alert(1)</script> طويل بما يكفي', p_expected_lock_version => 2)$$) -> 'details' -> 'fields',
  '["p_content"]'::jsonb, 'HTML مرفوض');
select is(
  pg_temp.err($$select public.admin_save_policy_draft('ADVERTISING', 'عنوان', 'رابط [خطر](javascript:alert(1)) في نص طويل بما يكفي', p_expected_lock_version => 2)$$) -> 'details' -> 'content_problems',
  '["bad_link"]'::jsonb, 'رابط javascript مرفوض');
select is(
  pg_temp.err($$select public.admin_save_policy_draft('ADVERTISING', 'ع', 'نص طويل بما يكفي للاختبار هنا', p_expected_lock_version => 2)$$) -> 'details' -> 'fields',
  '["p_title"]'::jsonb, 'عنوان قصير مرفوض');
select is(
  pg_temp.err($$select public.admin_publish_policy('ADVERTISING', 2)$$) ->> 'code',
  'FORBIDDEN', 'المحرر لا ينشر (فصل التحرير عن النشر)');

------------------------------------------------------------------------------
-- النشر الأول
------------------------------------------------------------------------------

select pg_temp.login('00000000-0000-0000-0000-0000000000e4', 'aal2');
select is(pg_temp.err($$select public.admin_publish_policy('ADVERTISING', 1)$$) ->> 'code',
  'VERSION_CHANGED', 'النشر بقفل قديم يرفض');
select is(pg_temp.err($$select public.admin_publish_policy('ADVERTISING', 2)$$) -> 'details' -> 'content_problems',
  '["placeholders"]'::jsonb, 'لا نشر لنص فيه علامات استكمال');
select is(pg_temp.err($$select public.admin_save_policy_draft('ADVERTISING', 'سياسة', 'نص طويل بما يكفي للاختبار هنا')$$) ->> 'code',
  'FORBIDDEN', 'الناشر وحده لا يحرر');

select pg_temp.login('00000000-0000-0000-0000-0000000000e3', 'aal2');
select is(
  (public.admin_save_policy_draft('ADVERTISING', 'سياسة نشر الإعلانات', pg_temp.body('ج'),
    p_summary => 'ضوابط الإعلان في نوادر الإبل', p_expected_lock_version => 2)) ->> 'lock_version',
  '3', 'إزالة العلامات');
select pg_temp.login('00000000-0000-0000-0000-0000000000e4', 'aal2');
create temp table adv1 as select public.admin_publish_policy('ADVERTISING', 3) as d;
select is((select d ->> 'version' from adv1), '1', 'أول إصدار للسياسة');
select is((select d ->> 'status' from adv1), 'CURRENT', 'ساري فورًا');
select is((select d ->> 'published_by_email' from adv1), 'pol-publisher@example.test', 'ويسجل الناشر');
select is((select count(*)::int from public.policy_drafts where kind = 'ADVERTISING'), 0, 'المسودة تحذف عند النشر');
select ok(exists (select 1 from public.audit_log a where a.action = 'policy.published'
  and a.resource_id = 'ADVERTISING' and a.actor_id = '00000000-0000-0000-0000-0000000000e4'), 'النشر في سجل الإجراءات');
select ok(exists (select 1 from public.audit_log a where a.action = 'policy.draft_saved'
  and a.resource_id = 'ADVERTISING' and a.actor_id = '00000000-0000-0000-0000-0000000000e3'), 'وحفظ المسودة كذلك');

select set_config('request.jwt.claims', '', true);
set local role anon;
select is(public.get_public_policy('advertising-policy') ->> 'version', '1', 'الصفحة العامة تقرأ الإصدار المنشور');
select is(public.get_public_policy('advertising-policy') ->> 'content_format', 'MARKDOWN', 'بالمحتوى المنسق');
select ok(position('**' in public.get_public_policy('advertising-policy') ->> 'body') = 0
  and position('## ' in public.get_public_policy('advertising-policy') ->> 'body') = 0
  and position('• بند أول' in public.get_public_policy('advertising-policy') ->> 'body') > 0,
  'والنص العادي body بلا رموز التنسيق');
select ok(position('البريد (info@example.test)' in public.get_public_policy('advertising-policy') ->> 'body') > 0,
  'روابط البريد تظهر عنوانها في النص العادي');
select ok(exists (select 1 from jsonb_array_elements(public.get_public_policies()) p
  where p ->> 'slug' = 'advertising-policy' and p ->> 'summary' = 'ضوابط الإعلان في نوادر الإبل'), 'وتظهر في المركز بملخصها');
reset role;
-- pg_temp.err لا ينفذه anon (المنح الافتراضي مسحوب)؛ الفحص نفسه لا يعتمد على الدور.
select is(pg_temp.err($$select public.get_public_policy('contact')$$) ->> 'code', 'NOT_FOUND',
  'سياسة بلا إصدار منشور لا تظهر');

------------------------------------------------------------------------------
-- منع التعديل بأثر رجعي
------------------------------------------------------------------------------

select is(pg_temp.err(format($$update public.policy_documents set title = 'تغيير' where id = %s$$,
  (select d ->> 'id' from adv1))) ->> 'code', 'APPEND_ONLY', 'لا تعديل لإصدار منشور');
select is(pg_temp.err(format($$delete from public.policy_documents where id = %s$$,
  (select d ->> 'id' from adv1))) ->> 'code', 'APPEND_ONLY', 'ولا حذفه');
select is(pg_temp.err(format($$update public.policy_documents set withdrawn_at = now() where id = %s$$,
  (select d ->> 'id' from adv1))) ->> 'code', 'APPEND_ONLY', 'ولا سحب إصدار سار');

------------------------------------------------------------------------------
-- الجدولة وإلغاؤها والاستعادة
------------------------------------------------------------------------------

select pg_temp.login('00000000-0000-0000-0000-0000000000e3', 'aal2');
select lives_ok($$select public.admin_save_policy_draft('ADVERTISING', 'سياسة نشر الإعلانات', pg_temp.body('د'))$$,
  'مسودة الإصدار الثاني');
select pg_temp.login('00000000-0000-0000-0000-0000000000e4', 'aal2');
select is(pg_temp.err($$select public.admin_publish_policy('ADVERTISING', 1)$$) -> 'details' ->> 'reason',
  'change_summary_required', 'الإصدار التالي يتطلب ملخص التعديلات');
select pg_temp.login('00000000-0000-0000-0000-0000000000e3', 'aal2');
select lives_ok($$select public.admin_save_policy_draft('ADVERTISING', 'سياسة نشر الإعلانات', pg_temp.body('د'),
  p_change_summary => 'توضيح ضوابط الصور', p_expected_lock_version => 1)$$, 'إضافة الملخص');
select pg_temp.login('00000000-0000-0000-0000-0000000000e4', 'aal2');
create temp table adv2 as select public.admin_publish_policy('ADVERTISING', 2, now() + interval '2 days') as d;
select is((select d ->> 'status' from adv2), 'SCHEDULED', 'تاريخ سريان مستقبلي = مجدول');
select is(public.get_public_policy('advertising-policy') ->> 'version', '1', 'الإصدار المجدول لا يظهر قبل سريانه');
select is(public.admin_get_policy('ADVERTISING') -> 'scheduled' ->> 'version', '2', 'واللوحة تعرضه مجدولًا');
select ok(exists (select 1 from public.audit_log a where a.action = 'policy.scheduled' and a.resource_id = 'ADVERTISING'),
  'الجدولة في سجل الإجراءات');

select pg_temp.login('00000000-0000-0000-0000-0000000000e3', 'aal2');
select lives_ok($$select public.admin_save_policy_draft('ADVERTISING', 'سياسة نشر الإعلانات', pg_temp.body('هـ'),
  p_change_summary => 'تعديل آخر')$$, 'مسودة أخرى أثناء الجدولة');
select pg_temp.login('00000000-0000-0000-0000-0000000000e4', 'aal2');
select is(pg_temp.err($$select public.admin_publish_policy('ADVERTISING', 1)$$) -> 'details' ->> 'reason',
  'scheduled_exists', 'لا إصداران مجدولان أو متعارضان للسياسة نفسها');
select is((public.admin_cancel_scheduled_policy((select (d ->> 'id')::int from adv2), 'مراجعة قانونية')) ->> 'status',
  'WITHDRAWN', 'إلغاء الجدولة قبل السريان');
select is(pg_temp.err(format($$select public.admin_cancel_scheduled_policy(%s)$$, (select d ->> 'id' from adv2))) -> 'details' ->> 'reason',
  'not_scheduled', 'ولا يلغى مرتين');
select is(pg_temp.err(format($$select public.admin_cancel_scheduled_policy(%s)$$, (select d ->> 'id' from adv1))) -> 'details' ->> 'status',
  'CURRENT', 'ولا يلغى إصدار سار');

select pg_temp.login('00000000-0000-0000-0000-0000000000e3', 'aal2');
select is(
  (public.admin_restore_policy_version((select (d ->> 'id')::int from adv1), 1)) ->> 'restored_from_id',
  (select d ->> 'id' from adv1), 'استعادة الإصدار 1 إلى المسودة');
select pg_temp.login('00000000-0000-0000-0000-0000000000e4', 'aal2');
create temp table adv3 as select public.admin_publish_policy('ADVERTISING', 2) as d;
select is((select d ->> 'version' from adv3), '3', 'المستعاد ينشر إصدارًا جديدًا');
select is((select d ->> 'restored_from_id' from adv3), (select d ->> 'id' from adv1), 'ويحفظ مصدره');
select is(public.get_public_policy('advertising-policy') ->> 'version', '3', 'والصفحة العامة تقرأ الأحدث فورًا');
select is(
  (select array_agg(v ->> 'status' order by (v ->> 'version')::int) from jsonb_array_elements(public.admin_list_policy_versions('ADVERTISING')) v),
  array['SUPERSEDED', 'WITHDRAWN', 'CURRENT'], 'سجل الإصدارات كاملًا بحالاته');

------------------------------------------------------------------------------
-- الأرشفة
------------------------------------------------------------------------------

select is(pg_temp.err($$select public.admin_set_policy_archived('TERMS', true)$$) -> 'details' ->> 'reason',
  'required_policy', 'الشروط لا تؤرشف');
select is(public.admin_set_policy_archived('ADVERTISING', true, 'تجربة') ->> 'status', 'ARCHIVED', 'أرشفة سياسة اختيارية');
select is(pg_temp.err($$select public.get_public_policy('advertising-policy')$$) ->> 'code', 'NOT_FOUND', 'المؤرشفة لا تظهر للعامة');
select is(public.admin_set_policy_archived('ADVERTISING', false) ->> 'status', 'PUBLISHED', 'وإلغاء الأرشفة يعيدها');

------------------------------------------------------------------------------
-- موافقات الحساب وإعادة الموافقة
------------------------------------------------------------------------------

select pg_temp.login('00000000-0000-0000-0000-0000000000d1', 'aal1');
select is(
  (select array_agg(p ->> 'kind' order by p ->> 'kind') from jsonb_array_elements(public.get_my_account() -> 'pending_policies') p),
  array['PRIVACY', 'TERMS'], 'حساب جديد ينتظر الشروط والخصوصية فقط');
select is(
  jsonb_array_length(public.accept_policies(
    (select array_agg((d ->> 'id')::int) from jsonb_array_elements(public.get_current_policies()) d), 'ANDROID') -> 'pending_policies'),
  0, 'الموافقة بقناة');
select is((select array_agg(distinct channel) from public.policy_consents
  where user_id = '00000000-0000-0000-0000-0000000000d1'), array['ANDROID'], 'والقناة محفوظة');
select lives_ok($$select public.accept_policies((select array_agg((d ->> 'id')::int) from jsonb_array_elements(public.get_current_policies()) d))$$,
  'الاستدعاء القديم بوسيط واحد يعمل ولا يكرر');
select is((select count(*)::int from public.policy_consents where user_id = '00000000-0000-0000-0000-0000000000d1'), 2,
  'موافقة حساب واحدة لكل إصدار');

-- الشروط الحقيقية الأولى بعد النص المؤقت تطلب الموافقة حتى لو لم يحدد المحرر ذلك.
select pg_temp.login('00000000-0000-0000-0000-0000000000e1', 'aal2');
select lives_ok($$select public.admin_save_policy_draft('TERMS', 'الشروط والأحكام', pg_temp.body('شروط'),
  p_change_summary => 'النص المعتمد', p_requires_reconsent => false)$$, 'المدير يحرر الشروط');
create temp table terms2 as select public.admin_publish_policy('TERMS', 1) as d;
select is((select (d ->> 'requires_reconsent')::boolean from terms2), true, 'أول نص حقيقي بعد المؤقت يطلب الموافقة');
select pg_temp.login('00000000-0000-0000-0000-0000000000d1', 'aal1');
select is(
  (select array_agg(p ->> 'kind') from jsonb_array_elements(public.get_my_account() -> 'pending_policies') p),
  array['TERMS'], 'من وافق على المؤقت يطلب منه الإصدار الجديد');
-- ملف مكتمل حتى يكون نقص الموافقة هو المانع الوحيد من النشر.
update public.profiles set display_name = 'معلن السياسات', region_id = 1
  where id = '00000000-0000-0000-0000-0000000000d1';
select is(pg_temp.err($$select private.assert_can_publish('00000000-0000-0000-0000-0000000000d1')$$) ->> 'code',
  'POLICIES_NOT_ACCEPTED', 'ولا ينشر قبل الموافقة');
select lives_ok(format($$select public.accept_policies(array[%s], 'IOS')$$, (select d ->> 'id' from terms2)), 'يوافق');
select is(jsonb_array_length(public.get_my_account() -> 'pending_policies'), 0, 'فلا ينتظر شيئًا');

-- تعديل شكلي لا يطلب موافقة جديدة ممن وافق، ويطلبها من الجديد.
select pg_temp.login('00000000-0000-0000-0000-0000000000e1', 'aal2');
select lives_ok($$select public.admin_save_policy_draft('TERMS', 'الشروط والأحكام', pg_temp.body('شروط مصححة'),
  p_change_summary => 'تصحيح إملائي', p_requires_reconsent => false)$$, 'تعديل شكلي');
create temp table terms3 as select public.admin_publish_policy('TERMS', 1) as d;
select is((select (d ->> 'requires_reconsent')::boolean from terms3), false, 'لا يطلب إعادة الموافقة');
select pg_temp.login('00000000-0000-0000-0000-0000000000d1', 'aal1');
select is(jsonb_array_length(public.get_my_account() -> 'pending_policies'), 0, 'من وافق على الإصدار السابق لا يُسأل');
select pg_temp.login('00000000-0000-0000-0000-0000000000d2', 'aal1');
select is(
  (select array_agg((p ->> 'id')::int) from jsonb_array_elements(public.get_my_account() -> 'pending_policies') p where p ->> 'kind' = 'TERMS'),
  array[(select (d ->> 'id')::int from terms3)], 'والمستخدم الجديد يوافق على الإصدار الساري');

select pg_temp.login('00000000-0000-0000-0000-0000000000e1', 'aal2');
select lives_ok($$select public.admin_save_policy_draft('TERMS', 'الشروط والأحكام', pg_temp.body('شروط جوهرية'),
  p_change_summary => 'تعديل جوهري', p_requires_reconsent => true)$$, 'تعديل جوهري');
create temp table terms4 as select public.admin_publish_policy('TERMS', 1) as d;
select pg_temp.login('00000000-0000-0000-0000-0000000000d1', 'aal1');
select is(
  (select array_agg(p ->> 'kind') from jsonb_array_elements(public.get_my_account() -> 'pending_policies') p),
  array['TERMS'], 'التعديل الجوهري يطلب الموافقة من جديد');
select is((select count(*)::int from public.policy_consents where user_id = '00000000-0000-0000-0000-0000000000d1'), 3,
  'والموافقات السابقة محفوظة');
select is(pg_temp.err($$update public.policy_consents set channel = 'WEB' where user_id = '00000000-0000-0000-0000-0000000000d1'$$) ->> 'code',
  'APPEND_ONLY', 'لا تعديل لسجل موافقة');
select is(
  (select array_agg(distinct d ->> 'kind' order by d ->> 'kind') from jsonb_array_elements(public.get_current_policies()) d),
  array['PRIVACY', 'TERMS'], 'get_current_policies يبقى بالنوعين بعد النشر');

------------------------------------------------------------------------------
-- موافقة الدفع
------------------------------------------------------------------------------

update public.payment_settings set amount_halalas = 2300, period_days = 30, require_policy_consent = false where id;
insert into public.listings (id, owner_id, status, create_request_id) values
  ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000d1', 'DRAFT', gen_random_uuid()),
  ('00000000-0000-0000-0000-0000000000c2', '00000000-0000-0000-0000-0000000000d1', 'DRAFT', gen_random_uuid()),
  ('00000000-0000-0000-0000-0000000000c3', '00000000-0000-0000-0000-0000000000d2', 'DRAFT', gen_random_uuid());

select pg_temp.login('00000000-0000-0000-0000-0000000000d1', 'aal1');
select is((public.get_payment_terms() ->> 'policies_complete')::boolean, false,
  'دون سياسة الدفع والاسترداد المنشورة لا تكتمل شروط الدفع');
select is(pg_temp.err($$select public.accept_payment_policies('00000000-0000-0000-0000-0000000000c1', array[1], 2300, 30)$$) -> 'details' ->> 'reason',
  'payment_policies_not_published', 'ولا تقبل موافقة دفع');
select pg_temp.login('00000000-0000-0000-0000-0000000000e6', 'aal2');
select is(pg_temp.err($$select public.admin_set_payment_policy_consent(true)$$) -> 'details' ->> 'reason',
  'payment_policies_not_published', 'ولا يفعّل إلزام الموافقة قبل نشرها');

select pg_temp.login('00000000-0000-0000-0000-0000000000e1', 'aal2');
select lives_ok($$select public.admin_save_policy_draft('PAYMENT_REFUND', 'سياسة الدفع والاسترداد', pg_temp.body('دفع'))$$, 'مسودة الاسترداد');
select lives_ok($$select public.admin_publish_policy('PAYMENT_REFUND', 1)$$, 'ونشرها');

select pg_temp.login('00000000-0000-0000-0000-0000000000d1', 'aal1');
create temp table terms_now as select public.get_payment_terms() as t;
select is((select (t ->> 'amount_halalas')::int from terms_now), 2300, 'المبلغ من إعدادات الدفع');
select is((select t ->> 'renewal' from terms_now), 'MANUAL', 'والتجديد يدوي');
select is((select jsonb_array_length(t -> 'policies') from terms_now), 2, 'والإصداران المطلوبان');
create temp table req as select array_agg((p ->> 'document_id')::int order by (p ->> 'document_id')::int) as ids
  from terms_now, jsonb_array_elements(t -> 'policies') p;

select is(pg_temp.err(format($$select public.accept_payment_policies('00000000-0000-0000-0000-0000000000c1', array[%s], 2300, 30)$$,
  (select ids[1] from req))) -> 'details' ->> 'reason', 'policy_changed', 'إصدار ناقص أو قديم = إعادة التأكيد');
select is(pg_temp.err(format($$select public.accept_payment_policies('00000000-0000-0000-0000-0000000000c1', array[%s, %s], 2000, 30)$$,
  (select ids[1] from req), (select ids[2] from req))) -> 'details' ->> 'reason', 'price_changed', 'سعر مختلف = إعادة التأكيد');
select is(pg_temp.err(format($$select public.accept_payment_policies('00000000-0000-0000-0000-0000000000c3', array[%s, %s], 2300, 30)$$,
  (select ids[1] from req), (select ids[2] from req))) ->> 'code', 'NOT_FOUND', 'لا موافقة على إعلان غيره');
select is(pg_temp.err(format($$select public.accept_payment_policies('00000000-0000-0000-0000-0000000000c1', array[%s, %s], 2300, 30, 'X')$$,
  (select ids[1] from req), (select ids[2] from req))) -> 'details' -> 'fields', '["p_channel"]'::jsonb, 'قناة مجهولة مرفوضة');
select is(
  (public.accept_payment_policies('00000000-0000-0000-0000-0000000000c1', (select ids from req), 2300, 30, 'IOS')) -> 'document_ids',
  (select to_jsonb(ids) from req), 'موافقة الدفع على الإصدارين الساريين');
select is((select count(*)::int from public.policy_consents c where c.context = 'PAYMENT'
  and c.listing_id = '00000000-0000-0000-0000-0000000000c1' and c.channel = 'IOS' and c.quoted_amount_halalas = 2300), 2,
  'محفوظة بمرجع الإعلان والسعر والقناة');

select pg_temp.login('00000000-0000-0000-0000-0000000000e6', 'aal2');
select is((public.admin_set_payment_policy_consent(true, 'تجربة') ->> 'require_policy_consent')::boolean, true,
  'تفعيل إلزام الموافقة بعد نشر السياستين');

select set_config('request.jwt.claims', '', true);
create temp table pay1 as select public.begin_listing_payment('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1', true) as p;
select is(
  (select policy_document_ids from public.listing_payments where id = (select (p ->> 'payment_id')::uuid from pay1)),
  (select ids from req), 'الدفعة تحفظ الإصدارات الموافق عليها');
select is(pg_temp.err($$select public.begin_listing_payment('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c2', true)$$) -> 'details' ->> 'reason',
  'missing', 'لا دفعة لإعلان دون موافقة حين يكون الإلزام مفعلًا');
update public.payment_settings set amount_halalas = 2500 where id;
select is(pg_temp.err($$select public.begin_listing_payment('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1', true)$$) ->> 'code',
  'POLICIES_NOT_ACCEPTED', 'تغير السعر بعد الموافقة يتطلب تأكيدًا جديدًا');
select is((select amount_halalas from public.listing_payments where id = (select (p ->> 'payment_id')::uuid from pay1)), 2300,
  'والدفعة القائمة تبقى بسعرها');
update public.payment_settings set amount_halalas = 2300, require_policy_consent = false where id;
select is(
  (select policy_document_ids from public.listing_payments where id =
    (public.begin_listing_payment('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c2', true) ->> 'payment_id')::uuid),
  null, 'دون الإلزام تبدأ الدفعة كما كانت (توافق التطبيق الحالي)');

------------------------------------------------------------------------------
-- سجلات الموافقات
------------------------------------------------------------------------------

select pg_temp.login('00000000-0000-0000-0000-0000000000e2', 'aal2');
select is(pg_temp.err('select public.admin_list_policy_consents()') ->> 'code', 'FORBIDDEN',
  'الاطلاع على السياسات لا يكفي لسجلات الموافقات');
select pg_temp.login('00000000-0000-0000-0000-0000000000e5', 'aal2');
select is(jsonb_array_length(public.admin_list_policy_consents(p_user_id => '00000000-0000-0000-0000-0000000000d1')), 5,
  'صاحب القدرة يرى موافقات المستخدم كلها (حساب ودفع)');
select ok(not exists (select 1 from jsonb_array_elements(public.admin_list_policy_consents(p_user_id => '00000000-0000-0000-0000-0000000000d1')) c
  where c ? 'phone'), 'دون رقم الهاتف');
select is(jsonb_array_length(public.admin_list_policy_consents(p_user_id => '00000000-0000-0000-0000-0000000000d1', p_context => 'PAYMENT')), 2,
  'والتصفية بالسياق');
select ok(exists (select 1 from jsonb_array_elements(public.admin_policy_consent_stats() -> 'items') i
  where i ->> 'kind' = 'TERMS' and (i ->> 'payment_acceptances_total')::int >= 1), 'الإحصاءات تشمل موافقات الدفع');

select pg_temp.login('00000000-0000-0000-0000-0000000000d2', 'aal1');
set local role authenticated;
select is((select count(*)::int from public.policy_consents where user_id = '00000000-0000-0000-0000-0000000000d1'), 0,
  'المستخدم لا يرى موافقات غيره');
reset role;

------------------------------------------------------------------------------
-- بيانات المنشأة
------------------------------------------------------------------------------

select set_config('request.jwt.claims', '', true);
select ok(not (public.get_business_profile() ? 'legal_name'), 'الحقول الفارغة لا تظهر للعامة');
select pg_temp.login('00000000-0000-0000-0000-0000000000e3', 'aal2');
select is(pg_temp.err($$select public.admin_update_business_profile('{}'::jsonb, now())$$) ->> 'code', 'FORBIDDEN',
  'المحرر لا يعدل بيانات المنشأة');
select pg_temp.login('00000000-0000-0000-0000-0000000000e4', 'aal2');
create temp table bp as select public.admin_get_business_profile() as b;
select is(pg_temp.err(format($$select public.admin_update_business_profile('{"cr_number":"12"}'::jsonb, %L)$$,
  (select b ->> 'updated_at' from bp))) -> 'details' -> 'fields', '["cr_number"]'::jsonb, 'رقم سجل غير صالح');
select is(pg_temp.err($$select public.admin_update_business_profile('{"legal_name":"مؤسسة اختبار"}'::jsonb, '2000-01-01')$$) ->> 'code',
  'VERSION_CHANGED', 'تعديل متزامن مرفوض');
select is(public.admin_update_business_profile(
  jsonb_build_object('legal_name', 'مؤسسة اختبار', 'cr_number', '١٠١٠١٠١٠١٠'), (select (b ->> 'updated_at')::timestamptz from bp)) ->> 'cr_number',
  '1010101010', 'الحفظ يوحد الأرقام العربية');
select set_config('request.jwt.claims', '', true);
select is(public.get_business_profile() ->> 'legal_name', 'مؤسسة اختبار', 'وتظهر للعامة');
select ok(exists (select 1 from public.audit_log a where a.action = 'business_profile.updated'), 'والتعديل في سجل الإجراءات');

select * from finish();
rollback;
