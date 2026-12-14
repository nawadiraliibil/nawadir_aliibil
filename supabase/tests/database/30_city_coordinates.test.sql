-- ADMIN-SYNC-20261214 — الترحيل 32 city_coordinates (INT-011)
begin;

create extension if not exists pgtap with schema extensions;

select plan(22);

insert into auth.users (id, instance_id, aud, role, email) values
  ('00000000-0000-0000-0000-0000000000f7', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'city-admin@example.test'),
  ('00000000-0000-0000-0000-0000000000f8', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'city-other@example.test');
insert into public.admin_roles (user_id, role, capabilities) values
  ('00000000-0000-0000-0000-0000000000f7', 'MODERATOR', array['lookups.manage']),
  ('00000000-0000-0000-0000-0000000000f8', 'MODERATOR', array['reports.handle']);

create function pg_temp.login(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;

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

create function pg_temp.region() returns integer language sql as $$
  select id from public.regions where is_active order by id limit 1
$$;

-- البنية والتعبئة
select has_column('public', 'cities', 'lat', 'العمود lat');
select has_column('public', 'cities', 'lng', 'العمود lng');
select col_type_is('public', 'cities', 'lat', 'double precision', 'lat رقم عشري');
select is((select count(*)::integer from public.cities where (lat is null) <> (lng is null)), 0, 'الإحداثيان معًا أو لا شيء');
select is((select lat from public.cities where region_id = 1 and name_ar = 'الرياض'), 24.7136::double precision,
  'تعبئة الرياض من جدول الجوال');
select ok((select count(*) from public.cities where lat is not null) >= 140, 'معظم المدن معبأة');

-- القيود
select throws_ok($$update public.cities set lat = 40, lng = 46 where region_id = 1 and name_ar = 'الرياض'$$,
  '23514', null, 'خارج نطاق المملكة مرفوض');
select throws_ok($$update public.cities set lat = 24.7, lng = null where region_id = 1 and name_ar = 'الرياض'$$,
  '23514', null, 'إحداثي واحد مرفوض');

-- القراءة العامة
select set_config('request.jwt.claims', '', true);
set local role anon;
select is(
  (select e ->> 'lat' from jsonb_array_elements(public.get_published_settings() -> 'lookups' -> 'cities') e
    where e ->> 'name_ar' = 'الرياض' and (e ->> 'region_id')::integer = 1),
  '24.7136', 'get_published_settings يعيد lat');
select ok(
  (select bool_and(e ? 'lat' and e ? 'lng') from jsonb_array_elements(public.get_published_settings() -> 'lookups' -> 'cities') e),
  'كل مدينة فيها المفتاحان (null بلا إحداثيات)');
reset role;

-- admin_upsert_city
select pg_temp.login('00000000-0000-0000-0000-0000000000f8');
select is(pg_temp.err(format('select public.admin_upsert_city(null, %s, ''مدينة اختبار'')', pg_temp.region())) ->> 'code',
  'FORBIDDEN', 'بلا lookups.manage ممنوع');

select pg_temp.login('00000000-0000-0000-0000-0000000000f7');
create temp table new_city as
  select (public.admin_upsert_city(null, pg_temp.region(), 'مدينة اختبار', null, 24.5, 46.5) ->> 'id')::integer as id;
select is((select lat from public.cities where id = (select id from new_city)), 24.5::double precision, 'إضافة بإحداثيات');

-- إغفال الإحداثيات عند التعديل يبقيها (عميل قديم يعدل الاسم).
select lives_ok(format($$select public.admin_upsert_city(%s, %s, 'مدينة اختبار ٢')$$, (select id from new_city), pg_temp.region()),
  'تعديل الاسم بالوسائط الأربعة القديمة');
select is((select lng from public.cities where id = (select id from new_city)), 46.5::double precision, 'تبقى الإحداثيات');

select lives_ok(format($$select public.admin_upsert_city(%s, %s, 'مدينة اختبار ٢', null, 25.1, 45.2)$$, (select id from new_city), pg_temp.region()),
  'تحديث الإحداثيات');
select is((select lat::text || ',' || lng::text from public.cities where id = (select id from new_city)), '25.1,45.2', 'القيم الجديدة');

select lives_ok(format($$select public.admin_upsert_city(%s, %s, 'مدينة اختبار ٢', p_clear_coordinates => true)$$, (select id from new_city), pg_temp.region()),
  'إزالة الإحداثيات صراحة');
select ok((select lat is null and lng is null from public.cities where id = (select id from new_city)), 'أزيلت');

select is(pg_temp.err(format('select public.admin_upsert_city(null, %s, ''مدينة خطأ'', null, 24.5, null)', pg_temp.region())) -> 'fields',
  '["lat", "lng"]'::jsonb, 'إحداثي واحد مرفوض');
select is(pg_temp.err(format('select public.admin_upsert_city(null, %s, ''مدينة خطأ'', null, 12.0, 46.0)', pg_temp.region())) ->> 'code',
  'VALIDATION_FAILED', 'خارج نطاق المملكة مرفوض');
select is(pg_temp.err(format('select public.admin_upsert_city(null, %s, ''مدينة خطأ'', null, 24.5, 46.5, true)', pg_temp.region())) ->> 'code',
  'VALIDATION_FAILED', 'الإحداثيات مع طلب الإزالة متعارضان');
select is(
  (select details ->> 'lat' from public.audit_log
    where action = 'lookup.upserted' and resource_type = 'city' and resource_id = (select id from new_city)::text
    order by id desc limit 1),
  null, 'السجل يحفظ الإحداثيات بعد الإزالة');

select * from finish();
rollback;
