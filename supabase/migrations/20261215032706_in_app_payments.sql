-- 33 in_app_payments — MOBILE-PAY-INAPP-20261212 (TEAM-DEC-021، INT-013)
-- الدفع داخل التطبيق (بطاقة وApple Pay): ينشئ التطبيق الدفعة لدى ميسر مباشرة بالمفتاح
-- العام، ومعرفها `given_id` هو معرف صف listing_payments نفسه، فلا فاتورة. يبقى التأكيد
-- على الخادم: يجلب الدفعة من ميسر بالمفتاح السري ويطابق المبلغ والعملة.
-- مسار الفاتورة المستضافة يبقى كما هو للإصدارات السابقة من التطبيق.

-- p_direct: دفعة داخل التطبيق. لا يعاد فيها صف قديم (ميسر يرفض تكرار given_id بعد
-- محاولة فاشلة، والصف ذو الفاتورة لا يصلح معرفًا لدفعة مباشرة).
drop function public.begin_listing_payment(uuid, uuid);

create function public.begin_listing_payment(
  p_user uuid, p_listing_id uuid, p_direct boolean default false)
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

  if not p_direct then
    select * into v_existing from public.listing_payments pay
      where pay.listing_id = p_listing_id and pay.status = 'INITIATED'
        and pay.checkout_url is not null and pay.created_at > now() - interval '30 minutes'
      order by pay.created_at desc limit 1;
    if found then
      return pg_catalog.jsonb_build_object(
        'payment_id', v_existing.id, 'amount_halalas', v_existing.amount_halalas,
        'checkout_url', v_existing.checkout_url, 'reused', true);
    end if;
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

comment on function public.begin_listing_payment(uuid, uuid, boolean) is
  'service_role فقط: يبدأ دفعة اشتراك لإعلان المالك؛ وفي مسار الفاتورة (p_direct=false) يعيد دفعة حديثة قائمة. حد 10 دفعات/ساعة للمستخدم.';

-- الدفعات المعلقة: ذات الفاتورة وغيرها (invoice_id = null للدفع داخل التطبيق).
create or replace function public.list_pending_payments(p_user uuid, p_listing_id uuid)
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
    and pay.status = 'INITIATED'
    and pay.created_at > now() - interval '7 days'
$$;

comment on function public.list_pending_payments(uuid, uuid) is
  'service_role فقط: دفعات المالك المعلقة لإعلان (آخر 7 أيام)؛ invoice_id فارغ للدفع داخل التطبيق.';

-- p_invoice_id = null: دفعة داخل التطبيق، ومعرف ميسر هو معرف صف الدفعة.
create or replace function public.complete_listing_payment(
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
  if p_invoice_id is not null then
    select * into v_pay from public.listing_payments pay
      where pay.moyasar_invoice_id = p_invoice_id for update;
  else
    select * into v_pay from public.listing_payments pay
      where pay.id::text = p_moyasar_payment_id and pay.moyasar_invoice_id is null for update;
  end if;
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
