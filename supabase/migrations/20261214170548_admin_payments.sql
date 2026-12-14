-- 31 admin_payments — ADMIN-SYNC-20261214 (TEAM-DEC-019، INT-012)
-- دوال الإدارة للدفع عبر ميسر. إضافة فقط: لا تغير جداول الدفع ولا دوال التطبيق ودوال Edge.
--   - القدرة الجديدة payments.read: الاطلاع على المدفوعات والاشتراكات والإيراد.
--   - تعديل إعدادات الدفع (الإنفاذ والمبلغ والمدة) بالقدرة القائمة settings.manage، ويسري
--     فورًا ويسجل في سجل الإجراءات (من/إلى والملاحظة). المبلغ والمدة الجديدان يخصان الدفعات
--     الجديدة فقط؛ الدفعة القائمة تحفظ مبلغها ومدتها لحظة إنشائها.
-- لا بيانات بطاقات في النظام أصلًا؛ تعرض مراجع ميسر (الفاتورة والدفعة) للمطابقة مع لوحة ميسر.

------------------------------------------------------------------------------
-- القدرة الجديدة payments.read (تمنح للمشرف؛ المدير يملكها ضمنًا)
------------------------------------------------------------------------------

create or replace function private.all_capabilities()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array[
    'listings.review', 'listings.hide', 'accounts.manage', 'reports.handle',
    'evidence.read', 'comments.moderate', 'ratings.moderate', 'lookups.manage',
    'settings.manage', 'staff.manage', 'audit.read', 'stats.read',
    'promotions.manage', 'payments.read'
  ]::text[]
$$;

-- ترتيب قائمة المدفوعات في اللوحة (الأحدث أولًا) وجمع الإيراد بتاريخ الدفع.
create index listing_payments_created_idx on public.listing_payments (created_at desc, id desc);
create index listing_payments_paid_idx on public.listing_payments (paid_at) where status = 'PAID';

------------------------------------------------------------------------------
-- مساعدات
------------------------------------------------------------------------------

create function private.payment_settings_json()
returns jsonb
language sql
stable
set search_path = ''
as $$
  select pg_catalog.jsonb_build_object(
    'enforce_payment', s.enforce_payment,
    'amount_halalas', s.amount_halalas,
    'currency', 'SAR',
    'period_days', s.period_days,
    'updated_at', s.updated_at)
  from public.payment_settings s
  where s.id
$$;

-- عنوان الإعلان المعروض: النسخة المنشورة للمنشور والمخفي، وإلا آخر نسخة.
create function private.listing_admin_title(p_listing public.listings)
returns text
language sql
stable
set search_path = ''
as $$
  select v.title from public.listing_versions v
  where v.id = coalesce(
    case when p_listing.status in ('PUBLISHED', 'HIDDEN') then p_listing.published_version_id end,
    p_listing.current_version_id)
$$;

------------------------------------------------------------------------------
-- الإعدادات
------------------------------------------------------------------------------

create function public.admin_get_payment_settings()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.has_staff_capability('settings.manage') then
    perform private.require_staff('payments.read');
  end if;
  return private.payment_settings_json();
end;
$$;

create function public.admin_update_payment_settings(
  p_enforce_payment boolean,
  p_amount_halalas integer,
  p_period_days integer,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_staff('settings.manage');
  v_before jsonb := private.payment_settings_json();
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_fields jsonb := '[]'::jsonb;
begin
  if p_enforce_payment is null then
    v_fields := v_fields || '["p_enforce_payment"]'::jsonb;
  end if;
  if p_amount_halalas is null or p_amount_halalas not between 100 and 1000000 then
    v_fields := v_fields || '["p_amount_halalas"]'::jsonb;
  end if;
  if p_period_days is null or p_period_days not between 1 and 366 then
    v_fields := v_fields || '["p_period_days"]'::jsonb;
  end if;
  if char_length(v_note) > 500 then
    v_fields := v_fields || '["p_note"]'::jsonb;
  end if;
  if pg_catalog.jsonb_array_length(v_fields) > 0 then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object('fields', v_fields));
  end if;

  update public.payment_settings s
    set enforce_payment = p_enforce_payment, amount_halalas = p_amount_halalas,
        period_days = p_period_days, updated_at = now()
    where s.id;

  perform private.audit(v_uid, 'payment.settings_updated', 'payment_settings', null,
    pg_catalog.jsonb_build_object(
      'from', pg_catalog.jsonb_build_object(
        'enforce_payment', v_before -> 'enforce_payment',
        'amount_halalas', v_before -> 'amount_halalas',
        'period_days', v_before -> 'period_days'),
      'to', pg_catalog.jsonb_build_object(
        'enforce_payment', p_enforce_payment,
        'amount_halalas', p_amount_halalas,
        'period_days', p_period_days)),
    null, v_note);

  return private.payment_settings_json();
end;
$$;

------------------------------------------------------------------------------
-- المدفوعات والاشتراكات والإيراد (القدرة payments.read)
------------------------------------------------------------------------------

-- قائمة الدفعات، الأحدث إنشاءً أولًا، بمؤشر (created_at, id). p_query: مرجع الإعلان أو معرفه
-- أو معرف الدفعة أو مرجع ميسر (تطابق تام)، أو جزء من العنوان أو اسم المعلن.
create function public.admin_list_payments(
  p_status text default null,
  p_query text default null,
  p_limit integer default 50,
  p_after_created_at timestamptz default null,
  p_after_id uuid default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_query text := nullif(pg_catalog.lower(btrim(coalesce(p_query, ''))), '');
begin
  perform private.require_staff('payments.read');
  if (p_status is not null and p_status not in ('INITIATED', 'PAID'))
    or p_limit is null or p_limit not between 1 and 200
    or ((p_after_created_at is null) <> (p_after_id is null))
    or char_length(v_query) > 100
  then
    perform private.raise_error('VALIDATION_FAILED',
      pg_catalog.jsonb_build_object('fields', pg_catalog.jsonb_build_array('p_status', 'p_query', 'p_limit', 'cursor')));
  end if;

  return coalesce((
    select pg_catalog.jsonb_agg(q.item order by q.created_at desc, q.id desc)
    from (
      select lp.created_at, lp.id,
        pg_catalog.jsonb_build_object(
          'id', lp.id,
          'status', lp.status,
          'amount_halalas', lp.amount_halalas,
          'currency', lp.currency,
          'period_days', lp.period_days,
          'created_at', lp.created_at,
          'paid_at', lp.paid_at,
          'moyasar_invoice_id', lp.moyasar_invoice_id,
          'moyasar_payment_id', lp.moyasar_payment_id,
          'listing_id', l.id,
          'public_ref', l.public_ref,
          'listing_status', l.status,
          'listing_deleted', l.deleted_at is not null,
          'title', private.listing_admin_title(l),
          'owner_id', lp.owner_id,
          'owner_display_name', p.display_name) as item
      from public.listing_payments lp
      join public.listings l on l.id = lp.listing_id
      join public.profiles p on p.id = lp.owner_id
      where (p_status is null or lp.status = p_status)
        and (p_after_created_at is null or (lp.created_at, lp.id) < (p_after_created_at, p_after_id))
        and (
          v_query is null
          or l.public_ref = v_query
          or l.id::text = v_query
          or lp.id::text = v_query
          or pg_catalog.lower(coalesce(lp.moyasar_payment_id, '')) = v_query
          or pg_catalog.lower(coalesce(lp.moyasar_invoice_id, '')) = v_query
          or pg_catalog.strpos(pg_catalog.lower(coalesce(private.listing_admin_title(l), '')), v_query) > 0
          or pg_catalog.strpos(pg_catalog.lower(coalesce(p.display_name, '')), v_query) > 0
        )
      order by lp.created_at desc, lp.id desc
      limit p_limit
    ) q
  ), '[]'::jsonb);
end;
$$;

-- ملخص الإيراد والاشتراكات. الشهر بتوقيت الرياض. as_of وقت الحساب.
create function public.admin_payment_stats()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_month_start timestamptz :=
    pg_catalog.date_trunc('month', now() at time zone 'Asia/Riyadh') at time zone 'Asia/Riyadh';
begin
  perform private.require_staff('payments.read');

  return pg_catalog.jsonb_build_object(
    'as_of', now(),
    'month_start', v_month_start,
    'settings', private.payment_settings_json(),
    'revenue', (
      select pg_catalog.jsonb_build_object(
        'month_halalas', coalesce(sum(lp.amount_halalas) filter (where lp.paid_at >= v_month_start), 0),
        'month_count', count(*) filter (where lp.paid_at >= v_month_start),
        'last_30d_halalas', coalesce(sum(lp.amount_halalas) filter (where lp.paid_at >= now() - interval '30 days'), 0),
        'total_halalas', coalesce(sum(lp.amount_halalas), 0),
        'total_count', count(*))
      from public.listing_payments lp
      where lp.status = 'PAID'),
    -- آخر ستة أشهر بتوقيت الرياض، الأقدم أولًا، والشهر بلا دفعات بصفر.
    'monthly', (
      select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
          'month', pg_catalog.to_char(m.month_start, 'YYYY-MM'),
          'amount_halalas', coalesce(x.amount, 0),
          'count', coalesce(x.cnt, 0))
        order by m.month_start)
      from pg_catalog.generate_series(
          pg_catalog.date_trunc('month', now() at time zone 'Asia/Riyadh') - interval '5 months',
          pg_catalog.date_trunc('month', now() at time zone 'Asia/Riyadh'),
          interval '1 month') as m(month_start)
      left join lateral (
        select sum(lp.amount_halalas) as amount, count(*) as cnt
        from public.listing_payments lp
        where lp.status = 'PAID'
          and lp.paid_at >= m.month_start at time zone 'Asia/Riyadh'
          and lp.paid_at < (m.month_start + interval '1 month') at time zone 'Asia/Riyadh'
      ) x on true),
    'subscriptions', (
      select pg_catalog.jsonb_build_object(
        'active', count(*) filter (where s.paid_until > now()),
        'expiring_7d', count(*) filter (where s.paid_until > now() and s.paid_until <= now() + interval '7 days'),
        -- منشور انتهى اشتراكه ولم تؤرشفه expire_unpaid_listings بعد (المجدول لم يعمل).
        'overdue_published', count(*) filter (
          where s.paid_until <= now() and l.status = 'PUBLISHED' and l.deleted_at is null),
        -- مؤرشف بانتهاء الاشتراك، يعود منشورًا عند التجديد.
        'auto_expired', count(*) filter (
          where s.auto_expired and l.status = 'ARCHIVED' and l.deleted_at is null))
      from public.listing_subscriptions s
      join public.listings l on l.id = s.listing_id),
    -- منشور بلا اشتراك قط (نشر قبل الإنفاذ): لا يؤرشف ولا يطالب (قرار مفتوح في TEAM-DEC-019).
    'published_without_subscription', (
      select count(*) from public.listings l
      where l.status = 'PUBLISHED' and l.deleted_at is null
        and not exists (select 1 from public.listing_subscriptions s where s.listing_id = l.id)),
    'initiated_24h', (
      select count(*) from public.listing_payments lp
      where lp.status = 'INITIATED' and lp.created_at > now() - interval '24 hours'));
end;
$$;

-- اشتراك إعلان واحد لصفحة الإعلان في اللوحة. الدفعات (حتى 20) لمن يملك payments.read فقط.
create function public.admin_get_listing_subscription(p_listing_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_can_payments boolean := public.has_staff_capability('payments.read');
  v_sub public.listing_subscriptions;
begin
  if not v_can_payments and not public.has_staff_capability('listings.hide') then
    perform private.require_staff('listings.review');
  end if;

  if not exists (select 1 from public.listings l where l.id = p_listing_id) then
    perform private.raise_error('NOT_FOUND', pg_catalog.jsonb_build_object('resource', 'listing'));
  end if;

  select * into v_sub from public.listing_subscriptions s where s.listing_id = p_listing_id;

  return pg_catalog.jsonb_build_object(
    'listing_id', p_listing_id,
    'enforced', (select ps.enforce_payment from public.payment_settings ps where ps.id),
    'paid_until', v_sub.paid_until,
    'active', coalesce(v_sub.paid_until > now(), false),
    'auto_expired', coalesce(v_sub.auto_expired, false),
    'updated_at', v_sub.updated_at,
    'paid_count', (
      select count(*) from public.listing_payments lp
      where lp.listing_id = p_listing_id and lp.status = 'PAID'),
    'payments', case when v_can_payments then coalesce((
      select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
          'id', x.id, 'status', x.status, 'amount_halalas', x.amount_halalas, 'currency', x.currency,
          'period_days', x.period_days, 'created_at', x.created_at, 'paid_at', x.paid_at)
        order by x.created_at desc, x.id desc)
      from (
        select * from public.listing_payments lp
        where lp.listing_id = p_listing_id
        order by lp.created_at desc, lp.id desc
        limit 20
      ) x
    ), '[]'::jsonb) end);
end;
$$;

------------------------------------------------------------------------------
-- الصلاحيات والتوثيق
------------------------------------------------------------------------------

comment on function public.admin_get_payment_settings() is
  'إعدادات الدفع: الإنفاذ والمبلغ بالهللات والمدة بالأيام. القدرة: payments.read أو settings.manage.';
comment on function public.admin_update_payment_settings(boolean, integer, integer, text) is
  'تعديل إعدادات الدفع؛ يسري فورًا ويسجل. المبلغ 100..1000000 هللة، المدة 1..366 يومًا. القدرة: settings.manage.';
comment on function public.admin_list_payments(text, text, integer, timestamptz, uuid) is
  'قائمة دفعات الاشتراك للموظف، الأحدث أولًا، بمؤشر (created_at, id). القدرة: payments.read.';
comment on function public.admin_payment_stats() is
  'ملخص الإيراد (الشهر بتوقيت الرياض، 30 يومًا، الإجمالي، آخر ستة أشهر) والاشتراكات. القدرة: payments.read.';
comment on function public.admin_get_listing_subscription(uuid) is
  'اشتراك إعلان واحد للوحة؛ الدفعات لمن يملك payments.read. القدرة: payments.read أو listings.review أو listings.hide.';

grant execute on function public.admin_get_payment_settings() to authenticated;
grant execute on function public.admin_update_payment_settings(boolean, integer, integer, text) to authenticated;
grant execute on function public.admin_list_payments(text, text, integer, timestamptz, uuid) to authenticated;
grant execute on function public.admin_payment_stats() to authenticated;
grant execute on function public.admin_get_listing_subscription(uuid) to authenticated;
