-- MOBILE-PAY-20261207 — الترحيل 30 listing_payments (TEAM-DEC-019، INT-012)
-- يُشغَّل بـ`supabase test db`، أو على قاعدة فيها بيانات داخل معاملة تُلغى.
begin;

create extension if not exists pgtap with schema extensions;

select plan(31);

insert into auth.users (id, instance_id, aud, role, phone) values
  ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', '966599990011'),
  ('00000000-0000-0000-0000-0000000000e2', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', '966599990012');

insert into public.listings (id, owner_id, status, create_request_id) values
  ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000e1', 'DRAFT', gen_random_uuid()),
  ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000e1', 'HIDDEN', gen_random_uuid());

create function pg_temp.login(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
$$;

-- الإعدادات الافتراضية: 23 ريالًا، 30 يومًا، الإنفاذ مغلق.
select is((select amount_halalas from public.payment_settings), 2300, 'المبلغ الافتراضي 2300 هللة = 23 ريالًا');
select is((select period_days from public.payment_settings), 30, 'مدة الاشتراك الافتراضية 30 يومًا');
select col_default_is('public', 'payment_settings', 'enforce_payment', 'false', 'الإنفاذ مغلق افتراضيًا');
-- قد يكون الإنفاذ مشغّلًا في القاعدة التي يُشغَّل عليها الاختبار؛ المعاملة تُلغى.
update public.payment_settings set enforce_payment = false;
select is(private.payment_required('00000000-0000-0000-0000-0000000000a1'), false, 'لا يمنع النشر والإنفاذ مغلق');

-- حالة الدفع للمالك.
select pg_temp.login('00000000-0000-0000-0000-0000000000e1');
select is(public.get_listing_payment_status('00000000-0000-0000-0000-0000000000a1') ->> 'amount_halalas', '2300', 'الحالة تعيد المبلغ');
select is((public.get_listing_payment_status('00000000-0000-0000-0000-0000000000a1') ->> 'active')::boolean, false, 'لا اشتراك ساريًا');
select is((public.get_listing_payment_status('00000000-0000-0000-0000-0000000000a2') ->> 'can_pay')::boolean, false, 'المخفي إداريًا لا يدفع عنه');

select pg_temp.login('00000000-0000-0000-0000-0000000000e2');
select throws_ok(
  $$select public.get_listing_payment_status('00000000-0000-0000-0000-0000000000a1')$$,
  'P0001', 'NOT_FOUND', 'غير المالك لا يقرأ حالة إعلان غيره');

-- بدء دفعة (دور الخادم).
reset role;
select is(
  (public.begin_listing_payment('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000a1') ->> 'amount_halalas'),
  '2300', 'تبدأ دفعة بـ2300 هللة');
select is((select count(*)::integer from public.listing_payments where listing_id = '00000000-0000-0000-0000-0000000000a1'), 1, 'صف دفعة واحد');
select throws_ok(
  $$select public.begin_listing_payment('00000000-0000-0000-0000-0000000000e2', '00000000-0000-0000-0000-0000000000a1')$$,
  'P0001', 'NOT_FOUND', 'غير المالك لا يبدأ دفعة');
select throws_ok(
  $$select public.begin_listing_payment('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000a2')$$,
  'P0001', 'INVALID_STATE', 'المخفي لا يدفع عنه');

select public.attach_payment_invoice(
  (select id from public.listing_payments where listing_id = '00000000-0000-0000-0000-0000000000a1'), 'inv_test_1', 'https://checkout.moyasar.com/invoices/inv_test_1');
select is(
  (public.begin_listing_payment('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000a1') ->> 'reused')::boolean,
  true, 'دفعة حديثة بفاتورة تعاد ولا تنشأ ثانية');
select is((select count(*)::integer from public.listing_payments where listing_id = '00000000-0000-0000-0000-0000000000a1'), 1, 'لا صف مكرر');
select is(
  jsonb_array_length(public.list_pending_payments('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000a1')),
  1, 'دفعة معلقة واحدة بفاتورتها');

-- تأكيد الدفع.
select throws_ok(
  $$select public.complete_listing_payment('inv_test_1', 'pm_1', 100, 'SAR')$$,
  'P0001', 'VALIDATION_FAILED', 'مبلغ مختلف عن المطلوب يرفض');
select is((select status from public.listing_payments where listing_id = '00000000-0000-0000-0000-0000000000a1'), 'INITIATED', 'الرفض لا يغير الحالة');

select is(
  (public.complete_listing_payment('inv_test_1', 'pm_1', 2300, 'SAR') ->> 'already_paid')::boolean,
  false, 'التأكيد الأول يمدد');
select is((select status from public.listing_payments where listing_id = '00000000-0000-0000-0000-0000000000a1'), 'PAID', 'الدفعة PAID');
select ok(
  (select paid_until from public.listing_subscriptions
    where listing_id = '00000000-0000-0000-0000-0000000000a1') > now() + interval '29 days',
  'الاشتراك يمتد نحو 30 يومًا');

-- التكرار آمن: لا تمديد ثانٍ.
select is(
  (public.complete_listing_payment('inv_test_1', 'pm_1', 2300, 'SAR') ->> 'already_paid')::boolean,
  true, 'إعادة الويبهوك لا تمدد مرة ثانية');
select ok(
  (select paid_until from public.listing_subscriptions
    where listing_id = '00000000-0000-0000-0000-0000000000a1') < now() + interval '31 days',
  'المدة لم تتضاعف');

-- الإنفاذ: يمنع الاشتراك المنتهي، ويسمح الساري.
update public.payment_settings set enforce_payment = true;
select is(private.payment_required('00000000-0000-0000-0000-0000000000a1'), false, 'اشتراك ساري: لا يمنع النشر');
update public.listing_subscriptions set paid_until = now() - interval '1 day'
  where listing_id = '00000000-0000-0000-0000-0000000000a1';
select is(private.payment_required('00000000-0000-0000-0000-0000000000a1'), true, 'اشتراك منتهٍ والإنفاذ مفعل: يمنع النشر');

-- الدفع داخل التطبيق (MOBILE-PAY-INAPP-20261212): صف جديد بلا فاتورة، ومعرف ميسر = معرف الصف.
create temp table direct_payment as
  select public.begin_listing_payment(
    '00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000a1', true) as r;
select is((select (r ->> 'reused')::boolean from direct_payment), false, 'الدفع المباشر لا يعيد صفًا قديمًا');
select is((select r ->> 'checkout_url' from direct_payment), null, 'بلا رابط دفع');
select is(
  jsonb_array_length(public.list_pending_payments('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000a1')),
  1, 'الدفعة المباشرة معلقة');
select throws_ok(
  format($$select public.complete_listing_payment(null, %L, 100, 'SAR')$$, (select r ->> 'payment_id' from direct_payment)),
  'P0001', 'VALIDATION_FAILED', 'مبلغ مختلف يرفض في الدفع المباشر');
select throws_ok(
  $$select public.complete_listing_payment(null, 'not-ours', 2300, 'SAR')$$,
  'P0001', 'NOT_FOUND', 'معرف ليس لنا يرفض');
select is(
  (public.complete_listing_payment(null, (select r ->> 'payment_id' from direct_payment), 2300, 'SAR') ->> 'already_paid')::boolean,
  false, 'الدفع المباشر يمدد');
select is(
  (public.complete_listing_payment(null, (select r ->> 'payment_id' from direct_payment), 2300, 'SAR') ->> 'already_paid')::boolean,
  true, 'وإعادته لا تمدد ثانية');

select * from finish();
rollback;
