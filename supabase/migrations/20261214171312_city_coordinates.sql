-- 32 city_coordinates — ADMIN-SYNC-20261214 (INT-011)
-- إحداثيات تقريبية لمركز كل مدينة، يقرؤها التطبيق من get_published_settings ليختار مدينة
-- الإعلان الجديد من موقع الجهاز، فتعمل المدينة التي تضيفها اللوحة أو تعيد تسميتها دون إصدار
-- جديد للتطبيق. إضافة غير كاسرة: العمودان اختياريان، والتطبيق يرجع إلى جدوله المضمن لمدينة
-- بلا إحداثيات وللخوادم القديمة.
-- admin_upsert_city يأخذ p_lat/p_lng اختياريين: إغفالهما يبقي الإحداثيات كما هي (فلا يمحوها
-- عميل قديم يعدل الاسم)، وp_clear_coordinates يزيلها صراحة.

alter table public.cities
  add column lat double precision,
  add column lng double precision,
  add constraint cities_coordinates_pair check ((lat is null) = (lng is null)),
  -- نطاق المملكة التقريبي (مع هامش).
  add constraint cities_coordinates_ksa check (
    lat is null or (lat between 16 and 33 and lng between 34 and 56));

comment on column public.cities.lat is 'خط العرض التقريبي لمركز المدينة (اختياري، مع lng).';
comment on column public.cities.lng is 'خط الطول التقريبي لمركز المدينة (اختياري، مع lat).';

-- التعبئة من جدول الجوال المضمن (mobile_app/lib/core/location/saudi_places.dart، _cityCoords)
-- بمطابقة الاسم داخل المنطقة، كما يطابق التطبيق اليوم. ما لا يطابق يبقى بلا إحداثيات.
update public.cities c
  set lat = s.lat, lng = s.lng
  from (values
    (1, 'الرياض', 24.7136, 46.6753),
    (1, 'الدرعية', 24.734, 46.575),
    (1, 'الخرج', 24.1556, 47.312),
    (1, 'الدوادمي', 24.5077, 44.3924),
    (1, 'المجمعة', 25.904, 45.345),
    (1, 'القويعية', 24.0737, 45.2806),
    (1, 'وادي الدواسر', 20.466, 44.786),
    (1, 'الأفلاج', 22.2833, 46.7333),
    (1, 'الزلفي', 26.299, 44.815),
    (1, 'شقراء', 25.24, 45.252),
    (1, 'حوطة بني تميم', 23.5, 46.78),
    (1, 'عفيف', 23.9065, 42.9172),
    (1, 'السليل', 20.4607, 45.5779),
    (1, 'ضرما', 24.603, 46.127),
    (1, 'المزاحمية', 24.473, 46.256),
    (1, 'رماح', 25.564, 47.16),
    (1, 'ثادق', 25.294, 45.865),
    (1, 'حريملاء', 25.126, 46.1),
    (1, 'الحريق', 23.624, 46.517),
    (1, 'الغاط', 26.027, 44.961),
    (1, 'مرات', 25.07, 45.46),
    (1, 'الدلم', 23.992, 47.163),
    (1, 'الرين', 23.53, 45.5),
    (2, 'مكة المكرمة', 21.3891, 39.8579),
    (2, 'جدة', 21.4858, 39.1925),
    (2, 'الطائف', 21.2703, 40.4158),
    (2, 'القنفذة', 19.1264, 41.0789),
    (2, 'الليث', 20.15, 40.2667),
    (2, 'رابغ', 22.7986, 39.0349),
    (2, 'خليص', 22.153, 39.318),
    (2, 'الخرمة', 21.913, 42.05),
    (2, 'رنية', 21.26, 42.85),
    (2, 'تربة', 21.214, 41.633),
    (2, 'الجموم', 21.617, 39.698),
    (2, 'الكامل', 22.26, 39.43),
    (2, 'المويه', 22.433, 41.758),
    (2, 'ميسان', 20.75, 40.83),
    (2, 'أضم', 20.46, 40.88),
    (2, 'العرضيات', 19.65, 41.48),
    (2, 'بحرة', 21.402, 39.45),
    (3, 'المدينة المنورة', 24.4672, 39.6111),
    (3, 'ينبع', 24.0895, 38.0618),
    (3, 'العلا', 26.6085, 37.9232),
    (3, 'المهد', 23.5, 40.859),
    (3, 'الحناكية', 24.883, 40.517),
    (3, 'بدر', 23.78, 38.79),
    (3, 'خيبر', 25.698, 39.292),
    (3, 'العيص', 25.06, 38.11),
    (3, 'وادي الفرع', 23.33, 39.58),
    (4, 'بريدة', 26.326, 43.975),
    (4, 'عنيزة', 26.084, 43.994),
    (4, 'الرس', 25.869, 43.498),
    (4, 'المذنب', 25.86, 44.222),
    (4, 'البكيرية', 26.144, 43.658),
    (4, 'البدائع', 25.98, 43.73),
    (4, 'الأسياح', 26.6, 44.25),
    (4, 'النبهانية', 25.85, 43.06),
    (4, 'رياض الخبراء', 26.054, 43.549),
    (4, 'عيون الجواء', 26.53, 43.62),
    (4, 'الشماسية', 26.32, 44.26),
    (4, 'عقلة الصقور', 25.84, 42.19),
    (4, 'ضرية', 24.73, 42.92),
    (5, 'الدمام', 26.4207, 50.0888),
    (5, 'الخبر', 26.2172, 50.1971),
    (5, 'الظهران', 26.2886, 50.114),
    (5, 'الأحساء', 25.383, 49.587),
    (5, 'حفر الباطن', 28.434, 45.963),
    (5, 'الجبيل', 27, 49.66),
    (5, 'القطيف', 26.565, 50.01),
    (5, 'الخفجي', 28.439, 48.491),
    (5, 'رأس تنورة', 26.643, 50.158),
    (5, 'بقيق', 25.934, 49.668),
    (5, 'النعيرية', 27.47, 48.488),
    (5, 'قرية العليا', 27.55, 47.7),
    (5, 'العديد', 24.4, 51.2),
    (6, 'أبها', 18.2164, 42.5053),
    (6, 'خميس مشيط', 18.3, 42.73),
    (6, 'بيشة', 20, 42.6),
    (6, 'النماص', 19.12, 42.13),
    (6, 'محايل عسير', 18.548, 42.053),
    (6, 'ظهران الجنوب', 17.66, 43.51),
    (6, 'تثليث', 19.53, 43.51),
    (6, 'سراة عبيدة', 18.09, 43.14),
    (6, 'رجال ألمع', 18.21, 42.27),
    (6, 'بلقرن', 19.59, 41.92),
    (6, 'أحد رفيدة', 18.21, 42.84),
    (6, 'المجاردة', 19.12, 41.92),
    (6, 'البرك', 18.21, 41.54),
    (6, 'بارق', 18.93, 41.93),
    (6, 'تنومة', 18.92, 42.16),
    (6, 'طريب', 18.54, 43.22),
    (6, 'الحرجة', 17.93, 43.37),
    (7, 'تبوك', 28.3838, 36.555),
    (7, 'الوجه', 26.245, 36.452),
    (7, 'ضباء', 27.351, 35.69),
    (7, 'تيماء', 27.633, 38.548),
    (7, 'أملج', 25.05, 37.265),
    (7, 'حقل', 29.286, 34.939),
    (7, 'البدع', 28.48, 35.01),
    (8, 'حائل', 27.5114, 41.7208),
    (8, 'بقعاء', 27.9, 42.4),
    (8, 'الغزالة', 26.79, 41.32),
    (8, 'الشنان', 27.18, 42.44),
    (8, 'الحائط', 25.99, 40.47),
    (8, 'السليمي', 26.28, 41.36),
    (8, 'الشملي', 26.9, 40.33),
    (8, 'موقق', 27.37, 41.18),
    (8, 'سميراء', 26.49, 42.12),
    (9, 'عرعر', 30.9753, 41.0381),
    (9, 'رفحاء', 29.62, 43.49),
    (9, 'طريف', 31.6725, 38.6637),
    (9, 'العويقيلة', 30.33, 42.25),
    (10, 'جازان', 16.8892, 42.5511),
    (10, 'صبيا', 17.1495, 42.6254),
    (10, 'أبو عريش', 16.969, 42.832),
    (10, 'صامطة', 16.596, 42.944),
    (10, 'بيش', 17.374, 42.536),
    (10, 'الدرب', 17.723, 42.252),
    (10, 'الحرث', 16.78, 43.2),
    (10, 'ضمد', 17.1, 42.78),
    (10, 'الريث', 17.58, 42.9),
    (10, 'فرسان', 16.702, 42.118),
    (10, 'الدائر', 17.34, 43.13),
    (10, 'العارضة', 17.04, 43.07),
    (10, 'أحد المسارحة', 16.71, 42.955),
    (10, 'العيدابي', 17.24, 43),
    (10, 'فيفاء', 17.25, 43.1),
    (10, 'الطوال', 16.47, 42.97),
    (10, 'هروب', 17.46, 42.87),
    (11, 'نجران', 17.493, 44.127),
    (11, 'شرورة', 17.485, 47.113),
    (11, 'حبونا', 17.84, 44.15),
    (11, 'بدر الجنوب', 17.83, 43.72),
    (11, 'يدمة', 18.55, 44.2),
    (11, 'خباش', 17.6, 44.7),
    (11, 'الخرخير', 18.74, 51.12),
    (12, 'الباحة', 20.0129, 41.4677),
    (12, 'بلجرشي', 19.859, 41.557),
    (12, 'المندق', 20.159, 41.283),
    (12, 'المخواة', 19.78, 41.43),
    (12, 'قلوة', 19.94, 41.33),
    (12, 'العقيق', 20.268, 41.65),
    (12, 'القرى', 20.18, 41.37),
    (12, 'الحجرة', 20.23, 41.05),
    (12, 'بني حسن', 20.09, 41.36),
    (13, 'سكاكا', 29.9697, 40.2064),
    (13, 'القريات', 31.332, 37.343),
    (13, 'دومة الجندل', 29.811, 39.867),
    (13, 'طبرجل', 30.5, 38.217)
  ) as s(region_id, name_ar, lat, lng)
  where c.region_id = s.region_id and c.name_ar = s.name_ar and c.lat is null;

------------------------------------------------------------------------------
-- القراءة العامة: lat/lng في lookups.cities (null لمدينة بلا إحداثيات)
------------------------------------------------------------------------------

create or replace function public.get_published_settings()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select pg_catalog.jsonb_build_object(
    'version', v.version,
    'published_at', v.published_at,
    'settings', v.content,
    'lookups', pg_catalog.jsonb_build_object(
      'regions', coalesce((
        select pg_catalog.jsonb_agg(
          pg_catalog.jsonb_build_object('id', r.id, 'name_ar', r.name_ar)
          order by r.sort_order, r.id)
        from public.regions r
        where r.is_active
      ), '[]'::jsonb),
      'cities', coalesce((
        select pg_catalog.jsonb_agg(
          pg_catalog.jsonb_build_object(
            'id', c.id, 'region_id', c.region_id, 'name_ar', c.name_ar, 'lat', c.lat, 'lng', c.lng)
          order by c.region_id, c.sort_order, c.id)
        from public.cities c
        join public.regions r on r.id = c.region_id
        where c.is_active and r.is_active
      ), '[]'::jsonb),
      'breeds', coalesce((
        select pg_catalog.jsonb_agg(
          pg_catalog.jsonb_build_object('id', b.id, 'name_ar', b.name_ar, 'requires_note', b.requires_note)
          order by b.sort_order, b.id)
        from public.breeds b
        where b.is_active
      ), '[]'::jsonb)
    )
  )
  from public.platform_settings s
  join public.settings_versions v on v.version = s.published_version
$$;

------------------------------------------------------------------------------
-- admin_upsert_city: وسائط الإحداثيات الاختيارية
------------------------------------------------------------------------------

-- استبدال لا تحميل زائد: توقيعان بقيم افتراضية يجعلان استدعاء PostgREST بالوسائط الأربعة ملتبسًا.
drop function public.admin_upsert_city(integer, integer, text, integer);

create function public.admin_upsert_city(
  p_id integer,
  p_region_id integer,
  p_name_ar text,
  p_sort_order integer default null,
  p_lat double precision default null,
  p_lng double precision default null,
  p_clear_coordinates boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_staff('lookups.manage');
  v_name text := private.clean_lookup_name(p_name_ar, 60);
  v_set_coords boolean := p_lat is not null or p_lng is not null;
  v_row public.cities;
begin
  if p_region_id is null
    or not exists (select 1 from public.regions r where r.id = p_region_id)
  then
    perform private.raise_error(
      'VALIDATION_FAILED', pg_catalog.jsonb_build_object('fields', pg_catalog.jsonb_build_array('region_id')));
  end if;

  -- الإحداثيان معًا داخل نطاق المملكة، ولا يجتمعان مع طلب الإزالة.
  if (v_set_coords and (
        p_lat is null or p_lng is null
        or p_lat not between 16 and 33 or p_lng not between 34 and 56
        or coalesce(p_clear_coordinates, false)))
  then
    perform private.raise_error(
      'VALIDATION_FAILED', pg_catalog.jsonb_build_object('fields', pg_catalog.jsonb_build_array('lat', 'lng')));
  end if;

  if p_id is null then
    insert into public.cities (region_id, name_ar, sort_order, lat, lng)
      values (p_region_id, v_name, coalesce(p_sort_order,
        (select coalesce(max(c.sort_order), 0) + 10 from public.cities c where c.region_id = p_region_id)),
        p_lat, p_lng)
      returning * into v_row;
  else
    update public.cities c set
        region_id = p_region_id, name_ar = v_name, sort_order = coalesce(p_sort_order, c.sort_order),
        lat = case when v_set_coords then p_lat when coalesce(p_clear_coordinates, false) then null else c.lat end,
        lng = case when v_set_coords then p_lng when coalesce(p_clear_coordinates, false) then null else c.lng end
      where c.id = p_id returning * into v_row;
    if not found then
      perform private.raise_error('NOT_FOUND', pg_catalog.jsonb_build_object('resource', 'city'));
    end if;
  end if;

  perform private.audit(
    v_actor, 'lookup.upserted', 'city', v_row.id::text,
    pg_catalog.jsonb_build_object(
      'created', p_id is null, 'name_ar', v_row.name_ar, 'region_id', v_row.region_id,
      'lat', v_row.lat, 'lng', v_row.lng));
  return pg_catalog.to_jsonb(v_row);
exception
  when unique_violation then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object(
      'fields', pg_catalog.jsonb_build_array('name_ar'), 'reason', 'duplicate'));
    return null;
  -- مدينة مستخدمة في إعلانات لا تنقل إلى منطقة أخرى.
  when foreign_key_violation then
    perform private.raise_error('INVALID_STATE', pg_catalog.jsonb_build_object('reason', 'in_use'));
    return null;
end;
$$;

comment on function public.admin_upsert_city(integer, integer, text, integer, double precision, double precision, boolean) is
  'إضافة مدينة تابعة لمنطقة أو تعديلها، مع إحداثيات اختيارية (إغفالها يبقيها، وp_clear_coordinates يزيلها). القدرة: lookups.manage.';

grant execute on function public.admin_upsert_city(integer, integer, text, integer, double precision, double precision, boolean) to authenticated;
