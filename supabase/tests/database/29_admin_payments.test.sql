-- ADMIN-SYNC-20261214 — الترحيل 31 admin_payments (TEAM-DEC-019، INT-012)
-- لا يفترض قاعدة فارغة ولا إعدادات افتراضية: الإحصاءات تقاس بالفرق قبل بيانات الاختبار وبعدها،
-- والقائمة تصفى بمعرفات الاختبار. يمنح الأدوار مباشرة (لا bootstrap_first_admin).
begin;

create extension if not exists pgtap with schema extensions;

select plan(46);

-- مالك بحساب هاتف، ومدير، ومشرفون: payments.read، listings.review، settings.manage، reports.handle.
insert into auth.users (id, instance_id, aud, role, phone) values
  ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', '966599990021');
insert into auth.users (id, instance_id, aud, role, email) values
  ('00000000-0000-0000-0000-0000000000f2', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pay-admin@example.test'),
  ('00000000-0000-0000-0000-0000000000f3', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pay-reader@example.test'),
  ('00000000-0000-0000-0000-0000000000f4', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pay-reviewer@example.test'),
  ('00000000-0000-0000-0000-0000000000f5', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pay-settings@example.test'),
  ('00000000-0000-0000-0000-0000000000f6', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'pay-other@example.test');
insert into public.admin_roles (user_id, role, capabilities) values
  ('00000000-0000-0000-0000-0000000000f2', 'ADMIN', array[]::text[]),
  ('00000000-0000-0000-0000-0000000000f3', 'MODERATOR', array['payments.read']),
  ('00000000-0000-0000-0000-0000000000f4', 'MODERATOR', array['listings.review']),
  ('00000000-0000-0000-0000-0000000000f5', 'MODERATOR', array['settings.manage']),
  ('00000000-0000-0000-0000-0000000000f6', 'MODERATOR', array['reports.handle']);

create function pg_temp.login(p_user uuid, p_aal text) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
$$;

-- رمز الخطأ وحقوله من استدعاء.
create function pg_temp.err(p_sql text) returns jsonb language plpgsql as $$
declare
  v_detail text;
begin
  execute p_sql;
  return null;
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return jsonb_build_object('code', sqlerrm, 'fields', (nullif(v_detail, '')::jsonb) -> 'fields');
end;
$$;

select ok('payments.read' = any (private.all_capabilities()), 'القدرة الجديدة payments.read معرفة');
select ok('promotions.manage' = any (private.all_capabilities()), 'القدرات السابقة باقية');

------------------------------------------------------------------------------
-- الصلاحيات
------------------------------------------------------------------------------

select set_config('request.jwt.claims', '', true);
set local role anon;
select throws_ok($$select public.admin_list_payments()$$, '42501', null, 'الزائر لا يستدعي دوال الدفع الإدارية');
select throws_ok($$select public.admin_payment_stats()$$, '42501', null, 'الزائر لا يقرأ الإيراد');
reset role;

select set_config('request.jwt.claims',
  json_build_object('sub', '00000000-0000-0000-0000-0000000000f2', 'role', 'authenticated', 'aal', 'aal2')::text, true);
set local role authenticated;
select lives_ok($$select public.admin_payment_stats()$$, 'authenticated يملك EXECUTE والمدير يقرأ');
reset role;

select pg_temp.login('00000000-0000-0000-0000-0000000000f1', 'aal1');
select is(pg_temp.err('select public.admin_list_payments()') ->> 'code', 'FORBIDDEN', 'المستخدم العادي ممنوع');
select pg_temp.login('00000000-0000-0000-0000-0000000000f3', 'aal1');
select is(pg_temp.err('select public.admin_list_payments()') ->> 'code', 'MFA_REQUIRED', 'الموظف دون aal2 يحتاج التحقق الثنائي');
select pg_temp.login('00000000-0000-0000-0000-0000000000f6', 'aal2');
select is(pg_temp.err('select public.admin_list_payments()') ->> 'code', 'FORBIDDEN', 'مشرف بلا payments.read ممنوع من القائمة');
select is(pg_temp.err('select public.admin_payment_stats()') ->> 'code', 'FORBIDDEN', 'ومن الإيراد');
select is(pg_temp.err('select public.admin_get_payment_settings()') ->> 'code', 'FORBIDDEN', 'ومن الإعدادات');

------------------------------------------------------------------------------
-- بيانات الاختبار والإحصاءات بالفرق
------------------------------------------------------------------------------

select pg_temp.login('00000000-0000-0000-0000-0000000000f3', 'aal2');
create temp table stats_before as select public.admin_payment_stats() as s;

insert into public.listings (id, owner_id, status, create_request_id) values
  ('00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000f1', 'ARCHIVED', gen_random_uuid()),
  ('00000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-0000000000f1', 'DRAFT', gen_random_uuid()),
  ('00000000-0000-0000-0000-0000000000b3', '00000000-0000-0000-0000-0000000000f1', 'ARCHIVED', gen_random_uuid());

insert into public.listing_payments
  (id, listing_id, owner_id, status, amount_halalas, period_days, moyasar_invoice_id, moyasar_payment_id, paid_at, created_at)
values
  ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000f1',
   'PAID', 2300, 30, 'inv_adm_test_1', 'pay_adm_test_1', now(), now() - interval '1 minute'),
  ('00000000-0000-0000-0000-0000000000c2', '00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000f1',
   'PAID', 2300, 30, 'inv_adm_test_2', 'pay_adm_test_2', now() - interval '2 minutes', now() - interval '3 minutes'),
  ('00000000-0000-0000-0000-0000000000c3', '00000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-0000000000f1',
   'INITIATED', 2300, 30, 'inv_adm_test_3', null, null, now());

insert into public.listing_subscriptions (listing_id, paid_until, auto_expired) values
  ('00000000-0000-0000-0000-0000000000b1', now() + interval '3 days', false),
  ('00000000-0000-0000-0000-0000000000b3', now() - interval '1 day', true);

create temp table stats_after as select public.admin_payment_stats() as s;

create function pg_temp.delta(p_path text[]) returns integer language sql as $$
  select ((select s #>> p_path from stats_after)::integer - (select s #>> p_path from stats_before)::integer)
$$;

select is(pg_temp.delta('{revenue,total_halalas}'), 4600, 'الإيراد الإجمالي يزيد بالدفعتين المؤكدتين فقط');
select is(pg_temp.delta('{revenue,total_count}'), 2, 'عدد الدفعات المؤكدة');
select is(pg_temp.delta('{revenue,month_halalas}'), 4600, 'إيراد الشهر الجاري بتوقيت الرياض');
select is(pg_temp.delta('{revenue,last_30d_halalas}'), 4600, 'إيراد آخر 30 يومًا');
select is(pg_temp.delta('{subscriptions,active}'), 1, 'اشتراك سارٍ واحد');
select is(pg_temp.delta('{subscriptions,expiring_7d}'), 1, 'وينتهي خلال سبعة أيام');
select is(pg_temp.delta('{subscriptions,auto_expired}'), 1, 'مؤرشف بانتهاء الاشتراك');
select is(pg_temp.delta('{initiated_24h}'), 1, 'دفعة لم تكتمل خلال 24 ساعة');
select is(jsonb_array_length((select s -> 'monthly' from stats_after)), 6, 'ستة أشهر في التقرير الشهري');
select is((select s -> 'monthly' -> 5 ->> 'month' from stats_after),
  to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM'), 'آخر شهر هو الشهر الجاري');
select ok((select s -> 'settings' ? 'enforce_payment' from stats_after), 'الملخص يتضمن الإعدادات');

------------------------------------------------------------------------------
-- القائمة
------------------------------------------------------------------------------

select is(jsonb_array_length(public.admin_list_payments(p_query => 'PAY_ADM_TEST_1')), 1, 'البحث بمرجع دفعة ميسر (دون حساسية حالة)');
select is(public.admin_list_payments(p_query => 'pay_adm_test_1') -> 0 ->> 'id',
  '00000000-0000-0000-0000-0000000000c1', 'يعيد الدفعة المطلوبة');
select is(
  (select array_agg(e ->> 'id' order by ord) from jsonb_array_elements(
    public.admin_list_payments(p_query => '00000000-0000-0000-0000-0000000000b1')) with ordinality as t(e, ord)),
  array['00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000c2'],
  'دفعات الإعلان الأحدث أولًا');
select is(jsonb_array_length(public.admin_list_payments(p_status => 'PAID', p_query => '00000000-0000-0000-0000-0000000000b2')),
  0, 'تصفية الحالة تستبعد غير المكتملة');
select is(public.admin_list_payments(p_status => 'INITIATED', p_query => '00000000-0000-0000-0000-0000000000b2') -> 0 ->> 'status',
  'INITIATED', 'وتعيدها بتصفية INITIATED');
select is(
  public.admin_list_payments(p_query => '00000000-0000-0000-0000-0000000000b1', p_limit => 1,
    p_after_created_at => now() - interval '1 minute', p_after_id => '00000000-0000-0000-0000-0000000000c1') -> 0 ->> 'id',
  '00000000-0000-0000-0000-0000000000c2', 'المؤشر يعيد الصفحة التالية');
select ok(not (public.admin_list_payments(p_query => 'pay_adm_test_1') -> 0 ? 'checkout_url'), 'لا يعرض رابط الفاتورة');
select is(pg_temp.err($$select public.admin_list_payments(p_limit => 0)$$) ->> 'code', 'VALIDATION_FAILED', 'حد الصفحة 1..200');
select is(pg_temp.err($$select public.admin_list_payments(p_status => 'FAILED')$$) ->> 'code', 'VALIDATION_FAILED', 'حالة غير معروفة');
select is(pg_temp.err($$select public.admin_list_payments(p_after_created_at => now())$$) ->> 'code', 'VALIDATION_FAILED', 'المؤشر الناقص مرفوض');

------------------------------------------------------------------------------
-- الإعدادات
------------------------------------------------------------------------------

select ok(public.admin_get_payment_settings() ? 'amount_halalas', 'صاحب payments.read يقرأ الإعدادات');
select is(pg_temp.err('select public.admin_update_payment_settings(true, 2300, 30)') ->> 'code', 'FORBIDDEN',
  'payments.read لا يكفي للتعديل');

select pg_temp.login('00000000-0000-0000-0000-0000000000f5', 'aal2');
select ok(public.admin_get_payment_settings() ? 'enforce_payment', 'settings.manage يقرأ الإعدادات');
select is(public.admin_update_payment_settings(true, 2500, 45, '  تجربة الاختبار  ') ->> 'amount_halalas', '2500',
  'settings.manage يعدل المبلغ');
select is((select period_days from public.payment_settings), 45, 'والمدة تحفظ');
select is(
  (select reason_text || '|' || (details -> 'to' ->> 'amount_halalas') from public.audit_log
    where action = 'payment.settings_updated' and actor_id = '00000000-0000-0000-0000-0000000000f5'
    order by id desc limit 1),
  'تجربة الاختبار|2500', 'التعديل مسجل بالملاحظة والقيمة الجديدة');
select is(pg_temp.err('select public.admin_update_payment_settings(true, 50, 0)') -> 'fields',
  '["p_amount_halalas", "p_period_days"]'::jsonb, 'المبلغ والمدة خارج الحدود يرفضان معًا');
select is(pg_temp.err('select public.admin_update_payment_settings(null, 2300, 30)') -> 'fields',
  '["p_enforce_payment"]'::jsonb, 'الإنفاذ إلزامي');

-- دالة التطبيق تقرأ الإعدادات الجديدة للدفعات الجديدة.
select set_config('request.jwt.claims',
  json_build_object('sub', '00000000-0000-0000-0000-0000000000f1', 'role', 'authenticated')::text, true);
select is(public.get_listing_payment_status('00000000-0000-0000-0000-0000000000b2') ->> 'amount_halalas', '2500',
  'التطبيق يرى المبلغ الجديد');

------------------------------------------------------------------------------
-- اشتراك إعلان واحد
------------------------------------------------------------------------------

select pg_temp.login('00000000-0000-0000-0000-0000000000f4', 'aal2');
select is((public.admin_get_listing_subscription('00000000-0000-0000-0000-0000000000b1') ->> 'active')::boolean, true,
  'مراجع الإعلانات يرى الاشتراك');
select is(public.admin_get_listing_subscription('00000000-0000-0000-0000-0000000000b1') -> 'payments', 'null'::jsonb,
  'دون الدفعات لمن لا يملك payments.read');
select is((public.admin_get_listing_subscription('00000000-0000-0000-0000-0000000000b3') ->> 'auto_expired')::boolean, true,
  'المؤرشف بالانتهاء معلّم');

select pg_temp.login('00000000-0000-0000-0000-0000000000f3', 'aal2');
select is(jsonb_array_length(public.admin_get_listing_subscription('00000000-0000-0000-0000-0000000000b1') -> 'payments'), 2,
  'صاحب payments.read يرى الدفعات');
select is(pg_temp.err($$select public.admin_get_listing_subscription('00000000-0000-0000-0000-0000000000ff')$$) ->> 'code',
  'NOT_FOUND', 'إعلان غير موجود');

select pg_temp.login('00000000-0000-0000-0000-0000000000f6', 'aal2');
select is(pg_temp.err($$select public.admin_get_listing_subscription('00000000-0000-0000-0000-0000000000b1')$$) ->> 'code',
  'FORBIDDEN', 'مشرف البلاغات وحده ممنوع');

select * from finish();
rollback;
