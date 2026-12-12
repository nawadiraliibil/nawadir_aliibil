-- 30 listing_payments — MOBILE-PAY-20261207 (TEAM-DEC-019، INT-012)
-- سداد اشتراك شهري لكل إعلان (23 ريالًا افتراضيًا) عبر بوابة ميسر (Moyasar).
-- لا تمر بيانات البطاقة بالنظام: الدفع في صفحة فاتورة ميسر المستضافة، وما يصلنا
-- معرّف الفاتورة والدفعة فقط. الجداول بلا وصول مباشر؛ القراءة للمالك عبر
-- get_listing_payment_status، والكتابة لدوال Edge بدور service_role وحده
-- (الدوال بلا GRANT لـanon/authenticated بحكم الافتراضي في baseline_security).
--
-- الإنفاذ مغلق افتراضيًا (payment_settings.enforce_payment = false): لا يتغير أي سلوك
-- حالي حتى يضبط المالك مفاتيح ميسر ثم يشغّل الإنفاذ يدويًا (انظر INT-012).
-- حين يشغّل: نشر مسودة (DRAFT) يتطلب اشتراكًا ساريًا، والإعلان المنشور الذي انتهى
-- اشتراكه يؤرشف عبر expire_unpaid_listings() ويعاد نشره تلقائيًا عند التجديد.
-- الإعلانات المنشورة التي لم تدفع قط تبقى كما هي (لا إخفاء رجعي).

------------------------------------------------------------------------------
-- الجداول
------------------------------------------------------------------------------

-- صف واحد. المبلغ بالهللات (2300 = 23 ريالًا) كي لا تدخل الكسور العشرية.
create table public.payment_settings (
  id boolean primary key default true check (id),
  enforce_payment boolean not null default false,
  amount_halalas integer not null default 2300 check (amount_halalas between 100 and 1000000),
  period_days integer not null default 30 check (period_days between 1 and 366),
  updated_at timestamptz not null default now()
);
insert into public.payment_settings default values;

create table public.listing_payments (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.listings (id),
  owner_id uuid not null references public.profiles (id),
  status text not null default 'INITIATED' check (status in ('INITIATED', 'PAID')),
  -- المبلغ المطلوب لحظة الإنشاء؛ تغيير الإعداد لاحقًا لا يغير دفعات قائمة.
  amount_halalas integer not null check (amount_halalas > 0),
  currency text not null default 'SAR' check (currency = 'SAR'),
  period_days integer not null check (period_days > 0),
  moyasar_invoice_id text unique,
  moyasar_payment_id text unique,
  checkout_url text check (checkout_url is null or checkout_url ~ '^https://'),
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint listing_payments_paid_has_time check (status <> 'PAID' or paid_at is not null)
);

create trigger listing_payments_set_updated_at before update on public.listing_payments
  for each row execute function private.set_updated_at();

create index listing_payments_listing_idx on public.listing_payments (listing_id, created_at desc);
create index listing_payments_owner_idx on public.listing_payments (owner_id, created_at desc);

-- اشتراك الإعلان: آخر موعد انتهاء. صف واحد لكل إعلان.
create table public.listing_subscriptions (
  listing_id uuid primary key references public.listings (id),
  paid_until timestamptz not null,
  -- أرشفته expire_unpaid_listings (لا المالك)، فيعاد نشره عند التجديد.
  auto_expired boolean not null default false,
  updated_at timestamptz not null default now()
);

create trigger listing_subscriptions_set_updated_at before update on public.listing_subscriptions
  for each row execute function private.set_updated_at();

create index listing_subscriptions_due_idx on public.listing_subscriptions (paid_until);

alter table public.payment_settings enable row level security;
alter table public.listing_payments enable row level security;
alter table public.listing_subscriptions enable row level security;

------------------------------------------------------------------------------
-- مساعدات
------------------------------------------------------------------------------

-- هل للإعلان اشتراك ساري الآن؟
create function private.listing_subscription_active(p_listing uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.listing_subscriptions s
    where s.listing_id = p_listing and s.paid_until > now())
$$;

-- هل يمنع الإنفاذ نشر الإعلان الآن؟
create function private.payment_required(p_listing uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select (select ps.enforce_payment from public.payment_settings ps)
    and not private.listing_subscription_active(p_listing)
$$;

------------------------------------------------------------------------------
-- دالة المالك: حالة الدفع للإعلان
------------------------------------------------------------------------------

create function public.get_listing_payment_status(p_listing_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_user();
  v_listing public.listings;
  v_settings public.payment_settings;
  v_paid_until timestamptz;
begin
  select * into v_listing from public.listings l
    where l.id = p_listing_id and l.owner_id = v_uid and l.deleted_at is null;
  if not found then
    perform private.raise_error('NOT_FOUND', pg_catalog.jsonb_build_object('resource', 'listing'));
  end if;
  select * into v_settings from public.payment_settings;
  select s.paid_until into v_paid_until from public.listing_subscriptions s
    where s.listing_id = p_listing_id;

  return pg_catalog.jsonb_build_object(
    'listing_id', p_listing_id,
    'enforced', v_settings.enforce_payment,
    'amount_halalas', v_settings.amount_halalas,
    'currency', 'SAR',
    'period_days', v_settings.period_days,
    'paid_until', v_paid_until,
    'active', coalesce(v_paid_until > now(), false),
    -- الدفع ممكن لإعلان تحت يد المالك؛ المخفي إداريًا لا يدفع عنه.
    'can_pay', v_listing.status in ('DRAFT', 'PUBLISHED', 'ARCHIVED'));
end;
$$;

comment on function public.get_listing_payment_status(uuid) is
  'حالة اشتراك الدفع لإعلان المالك: هل الإنفاذ مفعل، المبلغ بالهللات (SAR)، مدة الاشتراك بالأيام، موعد الانتهاء، وهل هو ساري.';

------------------------------------------------------------------------------
-- دوال الخادم (service_role فقط؛ تستدعيها دوال Edge)
------------------------------------------------------------------------------

-- يبدأ دفعة لإعلان مالكه [p_user] ويعيد صفها. إن وجدت دفعة بدأت قبل أقل من 30 دقيقة
-- بفاتورة صالحة تعاد (لا فواتير مكررة عند الضغط المتكرر).
create function public.begin_listing_payment(p_user uuid, p_listing_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_listing public.listings;
  v_settings public.payment_settings;
  v_existing public.listing_payments;
  v_payment public.listing_payments;
  v_recent integer;
begin
  select * into v_listing from public.listings l
    where l.id = p_listing_id and l.owner_id = p_user and l.deleted_at is null
    for update;
  if not found then
    perform private.raise_error('NOT_FOUND', pg_catalog.jsonb_build_object('resource', 'listing'));
  end if;
  if v_listing.status not in ('DRAFT', 'PUBLISHED', 'ARCHIVED') then
    perform private.raise_error(
      'INVALID_STATE', pg_catalog.jsonb_build_object('status', v_listing.status));
  end if;
  if exists (select 1 from public.profiles p where p.id = p_user and p.status <> 'ACTIVE') then
    perform private.raise_error('ACCOUNT_SUSPENDED');
  end if;

  select * into v_existing from public.listing_payments pay
    where pay.listing_id = p_listing_id and pay.status = 'INITIATED'
      and pay.checkout_url is not null and pay.created_at > now() - interval '30 minutes'
    order by pay.created_at desc limit 1;
  if found then
    return pg_catalog.jsonb_build_object(
      'payment_id', v_existing.id, 'amount_halalas', v_existing.amount_halalas,
      'checkout_url', v_existing.checkout_url, 'reused', true);
  end if;

  select count(*) into v_recent from public.listing_payments pay
    where pay.owner_id = p_user and pay.created_at > now() - interval '1 hour';
  if v_recent >= 10 then
    perform private.raise_error('RATE_LIMITED', pg_catalog.jsonb_build_object(
      'limit', 10, 'window_hours', 1));
  end if;

  select * into v_settings from public.payment_settings;
  insert into public.listing_payments (listing_id, owner_id, amount_halalas, period_days)
    values (p_listing_id, p_user, v_settings.amount_halalas, v_settings.period_days)
    returning * into v_payment;

  return pg_catalog.jsonb_build_object(
    'payment_id', v_payment.id, 'amount_halalas', v_payment.amount_halalas,
    'period_days', v_payment.period_days, 'checkout_url', null, 'reused', false);
end;
$$;

comment on function public.begin_listing_payment(uuid, uuid) is
  'service_role فقط: يبدأ دفعة اشتراك لإعلان المالك أو يعيد دفعة حديثة قائمة. حد 10 دفعات/ساعة للمستخدم.';

create function public.attach_payment_invoice(
  p_payment_id uuid, p_invoice_id text, p_checkout_url text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.listing_payments pay set
    moyasar_invoice_id = p_invoice_id, checkout_url = p_checkout_url
  where pay.id = p_payment_id and pay.status = 'INITIATED' and pay.moyasar_invoice_id is null;
  if not found then
    perform private.raise_error('NOT_FOUND', pg_catalog.jsonb_build_object('resource', 'payment'));
  end if;
end;
$$;

comment on function public.attach_payment_invoice(uuid, text, text) is
  'service_role فقط: يربط الدفعة بفاتورة ميسر ورابط صفحة الدفع.';

-- الدفعات المعلقة (بفاتورة) لإعلان المالك، للتحقق منها عند عودته من صفحة الدفع.
create function public.list_pending_payments(p_user uuid, p_listing_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'payment_id', pay.id, 'invoice_id', pay.moyasar_invoice_id) order by pay.created_at desc),
    '[]'::jsonb)
  from public.listing_payments pay
  where pay.listing_id = p_listing_id and pay.owner_id = p_user
    and pay.status = 'INITIATED' and pay.moyasar_invoice_id is not null
    and pay.created_at > now() - interval '7 days'
$$;

comment on function public.list_pending_payments(uuid, uuid) is
  'service_role فقط: دفعات المالك المعلقة لإعلان (آخر 7 أيام) بمعرفات فواتيرها.';

-- يؤكد دفعة مدفوعة تحقق منها الخادم لدى ميسر، ويمدد الاشتراك. آمنة للتكرار:
-- الدفعة المؤكدة تعاد كما هي دون تمديد ثانٍ (ويبهوك ميسر يعاد إرساله).
create function public.complete_listing_payment(
  p_invoice_id text, p_moyasar_payment_id text, p_amount integer, p_currency text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pay public.listing_payments;
  v_until timestamptz;
  v_restored boolean := false;
begin
  select * into v_pay from public.listing_payments pay
    where pay.moyasar_invoice_id = p_invoice_id for update;
  if not found then
    perform private.raise_error('NOT_FOUND', pg_catalog.jsonb_build_object('resource', 'payment'));
  end if;

  if v_pay.status = 'PAID' then
    select s.paid_until into v_until from public.listing_subscriptions s
      where s.listing_id = v_pay.listing_id;
    return pg_catalog.jsonb_build_object(
      'payment_id', v_pay.id, 'listing_id', v_pay.listing_id, 'paid_until', v_until,
      'already_paid', true);
  end if;

  -- المبلغ والعملة المدفوعان يجب أن يطابقا ما طلبناه؛ غير ذلك لا يمدد شيئًا.
  if p_amount is distinct from v_pay.amount_halalas or p_currency is distinct from v_pay.currency then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object(
      'fields', pg_catalog.jsonb_build_array('amount'), 'reason', 'amount_mismatch'));
  end if;

  update public.listing_payments pay set
    status = 'PAID', paid_at = now(), moyasar_payment_id = p_moyasar_payment_id
  where pay.id = v_pay.id;

  -- التمديد من نهاية الاشتراك الحالي إن كان ساريًا (التجديد المبكر لا يضيع أيامًا).
  insert into public.listing_subscriptions as s (listing_id, paid_until)
    values (v_pay.listing_id, now() + pg_catalog.make_interval(days => v_pay.period_days))
  on conflict (listing_id) do update set
    paid_until = greatest(s.paid_until, now()) + pg_catalog.make_interval(days => v_pay.period_days)
  returning paid_until into v_until;

  -- إعلان أرشفه انتهاء الاشتراك يعود منشورًا (نسخته المنشورة محفوظة).
  update public.listings l set
    status = 'PUBLISHED', status_changed_at = now(), visibility_updated_at = now()
  where l.id = v_pay.listing_id and l.status = 'ARCHIVED' and l.deleted_at is null
    and l.published_version_id is not null
    and exists (select 1 from public.listing_subscriptions s2
                where s2.listing_id = l.id and s2.auto_expired);
  v_restored := found;

  update public.listing_subscriptions s set auto_expired = false
    where s.listing_id = v_pay.listing_id and s.auto_expired;

  return pg_catalog.jsonb_build_object(
    'payment_id', v_pay.id, 'listing_id', v_pay.listing_id, 'paid_until', v_until,
    'already_paid', false, 'republished', v_restored);
end;
$$;

comment on function public.complete_listing_payment(text, text, integer, text) is
  'service_role فقط: يؤكد دفعة تحقق منها الخادم لدى ميسر (المبلغ بالهللات والعملة SAR) ويمدد الاشتراك ويعيد نشر ما أرشفه الانتهاء. آمنة للتكرار.';

-- يؤرشف المنشور الذي انتهى اشتراكه (للإعلانات التي دفعت مرة على الأقل). يستدعى دوريًا
-- من مجدول خارجي (Edge/Cron) بدور service_role؛ لا يفعل شيئًا والإنفاذ مغلق.
create function public.expire_unpaid_listings()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
begin
  if not (select ps.enforce_payment from public.payment_settings ps) then
    return 0;
  end if;

  with due as (
    update public.listings l set status = 'ARCHIVED', status_changed_at = now()
    from public.listing_subscriptions s
    where s.listing_id = l.id and s.paid_until <= now()
      and l.status = 'PUBLISHED' and l.deleted_at is null
    returning l.id)
  update public.listing_subscriptions s set auto_expired = true
    where s.listing_id in (select id from due);
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

comment on function public.expire_unpaid_listings() is
  'service_role فقط: يؤرشف المنشور الذي انتهى اشتراكه ويعلّمه auto_expired ليعود عند التجديد. يعيد عدد ما أُرشف. لا شيء إن كان الإنفاذ مغلقًا.';

------------------------------------------------------------------------------
-- submit_listing: نشر مسودة يتطلب اشتراكًا ساريًا حين يفعّل الإنفاذ
------------------------------------------------------------------------------

create or replace function public.submit_listing(p_listing_id uuid, p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_user();
  v_listing public.listings;
  v_version public.listing_versions;
  v_settings jsonb := private.published_settings();
  v_bad text[];
  v_limit integer := (v_settings #>> '{listing,daily_new_limit}')::integer;
  v_recent integer;
  v_oldest timestamptz;
begin
  if p_request_id is null then
    perform private.raise_error(
      'VALIDATION_FAILED', pg_catalog.jsonb_build_object('fields', pg_catalog.jsonb_build_array('request_id')));
  end if;

  -- يسلسل إرسال إعلانات الحساب لحساب حد اليوم بدقة.
  perform 1 from public.profiles p where p.id = v_uid for update;
  v_listing := private.lock_own_listing(p_listing_id, v_uid);

  -- طلب مكرر: لا ينشئ شيئًا ويعيد الحالة الحالية (AD-NFR-005).
  if exists (
    select 1 from public.listing_versions v
    where v.listing_id = p_listing_id and v.submit_request_id = p_request_id)
  then
    return private.listing_owner_json(p_listing_id);
  end if;

  -- حساب فعال، ملف مكتمل، موافقة على النصوص السارية (AD-FR-003).
  perform private.assert_can_publish(v_uid);

  -- المخفي إداريًا لا ينشره المعلن ولا يتجاوزه.
  if v_listing.status not in ('DRAFT', 'PUBLISHED') then
    perform private.raise_error(
      'INVALID_STATE', pg_catalog.jsonb_build_object('status', v_listing.status));
  end if;

  -- الدفع (TEAM-DEC-019): النشر من مسودة يلزمه اشتراك ساري إن فُعّل الإنفاذ.
  -- تعديل إعلان منشور لا يتطلب دفعًا جديدًا.
  if v_listing.status = 'DRAFT' and private.payment_required(p_listing_id) then
    perform private.raise_error('PAYMENT_REQUIRED', pg_catalog.jsonb_build_object(
      'listing_id', p_listing_id,
      'amount_halalas', (select ps.amount_halalas from public.payment_settings ps),
      'currency', 'SAR'));
  end if;

  v_version := private.require_draft_version(p_listing_id);

  if exists (
    select 1 from public.media m where m.version_id = v_version.id and m.status <> 'READY')
  then
    perform private.raise_error('MEDIA_NOT_READY', pg_catalog.jsonb_build_object('media_ids', (
      select pg_catalog.jsonb_agg(m.id) from public.media m
      where m.version_id = v_version.id and m.status <> 'READY')));
  end if;

  -- الاكتمال، والمزاد بموعد مستقبلي، ورقم تواصل واحد على الأقل.
  v_bad := private.listing_submit_errors(v_version, v_settings);
  if pg_catalog.cardinality(v_bad) > 0 then
    perform private.raise_error(
      'VALIDATION_FAILED', pg_catalog.jsonb_build_object('fields', pg_catalog.to_jsonb(v_bad)));
  end if;

  -- حد الإعلانات الجديدة يحتسب عند أول إرسال فقط (TEAM-DEC-011 البند 4).
  if v_listing.first_submitted_at is null then
    select count(*), min(l.first_submitted_at) into v_recent, v_oldest
      from public.listings l
      where l.owner_id = v_uid and l.first_submitted_at > now() - interval '24 hours';
    if v_recent >= v_limit then
      perform private.raise_error('RATE_LIMITED', pg_catalog.jsonb_build_object(
        'limit', v_limit, 'window_hours', 24, 'retry_at', v_oldest + interval '24 hours'));
    end if;
  end if;

  update public.listing_versions v set
    status = 'APPROVED',
    settings_version = (select s.published_version from public.platform_settings s),
    content_hash = private.listing_content_hash(v_version),
    submit_request_id = p_request_id,
    submitted_at = now(),
    decided_at = now()
  where v.id = v_version.id;

  perform private.publish_listing_version(p_listing_id, v_version.id);

  return private.listing_owner_json(p_listing_id);
end;
$$;

comment on function public.submit_listing(uuid, uuid) is
  'إرسال المسودة وينشرها مباشرة (لا مراجعة). يعيد الإعلان بحالة PUBLISHED وإصدار النسخة APPROVED؛ تعديل المنشور يسري فورًا. إعادة الطلب بالمعرف نفسه لا تنشئ إرسالًا ثانيًا. عند تفعيل الدفع، نشر المسودة يتطلب اشتراكًا ساريًا وإلا PAYMENT_REQUIRED.';

grant execute on function public.get_listing_payment_status(uuid) to authenticated;
