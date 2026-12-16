-- 35 policy_management — ADMIN-POLICIES-20261216
-- نظام موحد للسياسات القانونية والتجارية فوق الجدولين القائمين policy_documents وpolicy_consents
-- (لا نظام موازٍ):
--   - policies: سجل السياسات الست (المسار العام، الاسم، الترتيب، الأرشفة).
--   - policy_drafts: مسودة واحدة لكل سياسة بقفل تفاؤلي (lock_version) يمنع تعارض التعديلات.
--   - policy_documents: الإصدارات المنشورة، إضافة فقط. أضيف المحتوى المنسق وتاريخ السريان
--     والناشر وملخص التعديلات وإلزام إعادة الموافقة. التعديل الوحيد المسموح: سحب إصدار
--     مجدول قبل سريانه.
--   - policy_consents: صار سجل موافقات عامًا (الحساب والدفع) بالقناة ومرجع الإعلان والسعر
--     المعروض. لا تعديل لصف بعد إنشائه.
--   - business_profile: بيانات المنشأة المعروضة في الصفحات العامة (كل حقل اختياري).
--   - payment_settings.require_policy_consent: إلزام الموافقة قبل الدفع، مغلق افتراضيًا حتى
--     يصدر تطبيق يرسلها؛ begin_listing_payment يتحقق منها ويربط الدفعة بإصدارات السياسات.
-- التوافق: get_current_policies وpending_policies يبقيان على TERMS وPRIVACY بالحقول نفسها،
-- وbody يبقى نصًا عاديًا (يولد من المحتوى المنسق)، وaccept_policies يقبل الاستدعاء القديم.

------------------------------------------------------------------------------
-- القدرات
------------------------------------------------------------------------------

-- policies.view: الاطلاع على السياسات ومسوداتها وسجل إصداراتها.
-- policies.edit: تحرير المسودات واستعادة إصدار سابق إلى مسودة.
-- policies.publish: الاعتماد والنشر والجدولة وإلغاء الجدولة والأرشفة وبيانات المنشأة.
-- policies.consents.read: الاطلاع على سجلات الموافقات وإحصاءاتها.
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
    'promotions.manage', 'payments.read',
    'policies.view', 'policies.edit', 'policies.publish', 'policies.consents.read'
  ]::text[]
$$;

-- موظف يملك أيًا من القدرات المذكورة؛ وإلا خطأ require_staff للقدرة الأولى.
create function private.require_any_staff(p_caps text[])
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  v_cap text;
begin
  foreach v_cap in array p_caps loop
    if public.has_staff_capability(v_cap) then
      return private.require_staff(v_cap);
    end if;
  end loop;
  return private.require_staff(p_caps[1]);
end;
$$;

------------------------------------------------------------------------------
-- سجل السياسات
------------------------------------------------------------------------------

create table public.policies (
  kind public.policy_kind primary key,
  -- المسار العام الثابت: https://nawaderalibil.com/<slug>
  slug text not null unique check (slug ~ '^[a-z][a-z0-9-]{1,39}$'),
  name_ar text not null check (char_length(btrim(name_ar)) between 2 and 80),
  sort_order integer not null default 0,
  is_archived boolean not null default false,
  archived_at timestamptz,
  archived_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  -- الشروط والخصوصية والدفع والاسترداد مطلوبة لموافقات الحساب والدفع: لا تؤرشف.
  constraint policies_required_not_archived
    check (not is_archived or kind not in ('TERMS', 'PRIVACY', 'PAYMENT_REFUND'))
);

create trigger policies_set_updated_at before update on public.policies
  for each row execute function private.set_updated_at();

insert into public.policies (kind, slug, name_ar, sort_order) values
  ('TERMS', 'terms', 'الشروط والأحكام', 10),
  ('PRIVACY', 'privacy', 'سياسة الخصوصية', 20),
  ('PAYMENT_REFUND', 'refund-policy', 'سياسة الدفع والاسترداد', 30),
  ('ADVERTISING', 'advertising-policy', 'سياسة نشر الإعلانات', 40),
  ('COMPLAINTS', 'contact', 'سياسة الشكاوى والتواصل', 50),
  ('ACCOUNT_DELETION', 'account-deletion', 'سياسة حذف الحساب والبيانات', 60);

------------------------------------------------------------------------------
-- الإصدارات المنشورة: توسيع policy_documents (إضافة فقط)
------------------------------------------------------------------------------

alter table public.policy_documents
  add column summary text check (summary is null or char_length(summary) <= 300),
  -- المحتوى المنسق (Markdown مقيد: contracts/api/policy-content.md). NULL للإصدارات
  -- القديمة، ويعرض body بدلًا منه.
  add column content text check (content is null or char_length(content) <= 100000),
  add column change_summary text
    check (change_summary is null or char_length(change_summary) <= 1000),
  -- هل يطلب هذا الإصدار موافقة جديدة ممن وافق على إصدار أقدم (للشروط والخصوصية).
  add column requires_reconsent boolean not null default true,
  add column effective_at timestamptz,
  add column published_by uuid,
  add column restored_from_id integer references public.policy_documents (id),
  add column withdrawn_at timestamptz,
  add column withdrawn_by uuid,
  add column withdrawn_reason text
    check (withdrawn_reason is null or char_length(withdrawn_reason) <= 500);

-- تاريخ سريان الإصدارات القائمة = تاريخ نشرها. التعديل الوحيد على الصفوف القائمة، داخل
-- الترحيل، بإيقاف حارس الإضافة فقط مؤقتًا.
alter table public.policy_documents disable trigger policy_documents_append_only;
update public.policy_documents set effective_at = published_at where effective_at is null;
alter table public.policy_documents enable trigger policy_documents_append_only;

alter table public.policy_documents
  alter column effective_at set default now(),
  alter column effective_at set not null,
  add constraint policy_documents_kind_fkey
    foreign key (kind) references public.policies (kind),
  add constraint policy_documents_withdrawn_before_effective
    check (withdrawn_at is null or withdrawn_at <= effective_at);

-- حارس الإضافة فقط يستبدل بحارس يسمح بسحب إصدار مجدول قبل سريانه، ولا شيء غيره.
drop trigger policy_documents_append_only on public.policy_documents;

create function private.policy_documents_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE'
    and old.withdrawn_at is null
    and new.withdrawn_at is not null
    and old.effective_at > now()
    and (pg_catalog.to_jsonb(new) - 'withdrawn_at' - 'withdrawn_by' - 'withdrawn_reason')
      = (pg_catalog.to_jsonb(old) - 'withdrawn_at' - 'withdrawn_by' - 'withdrawn_reason')
  then
    return new;
  end if;
  perform private.raise_error(
    'APPEND_ONLY',
    pg_catalog.jsonb_build_object('table', tg_table_name, 'operation', tg_op));
  return null;
end;
$$;

create trigger policy_documents_guard
  before update or delete on public.policy_documents
  for each row execute function private.policy_documents_guard();

------------------------------------------------------------------------------
-- المسودات
------------------------------------------------------------------------------

create table public.policy_drafts (
  kind public.policy_kind primary key references public.policies (kind),
  title text not null check (char_length(btrim(title)) between 3 and 120),
  summary text check (summary is null or char_length(summary) <= 300),
  content text not null check (char_length(content) between 1 and 100000),
  change_summary text check (change_summary is null or char_length(change_summary) <= 1000),
  requires_reconsent boolean not null default false,
  -- الإصدار المنشور الذي بدأت منه المسودة، والإصدار المستعاد إن كانت استعادة.
  based_on_id integer references public.policy_documents (id),
  restored_from_id integer references public.policy_documents (id),
  -- يزيد مع كل حفظ؛ الحفظ والنشر يشترطان مطابقته (منع الكتابة فوق تعديل موظف آخر).
  lock_version integer not null default 1 check (lock_version > 0),
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid
);

------------------------------------------------------------------------------
-- بيانات المنشأة (صف واحد؛ تعرض الحقول المعبأة فقط في الصفحات العامة)
------------------------------------------------------------------------------

create table public.business_profile (
  id boolean primary key default true check (id),
  platform_name text not null default 'نوادر الإبل'
    check (char_length(btrim(platform_name)) between 2 and 80),
  legal_name text check (legal_name is null or char_length(legal_name) between 2 and 200),
  trade_name text check (trade_name is null or char_length(trade_name) between 2 and 200),
  cr_number text check (cr_number is null or cr_number ~ '^[0-9]{10}$'),
  unified_number text check (unified_number is null or unified_number ~ '^7[0-9]{9}$'),
  vat_number text check (vat_number is null or vat_number ~ '^3[0-9]{13}3$'),
  national_address text
    check (national_address is null or char_length(national_address) between 5 and 300),
  email text check (email is null or email ~* '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$'),
  phone text check (phone is null or phone ~ '^\+?[0-9]{7,15}$'),
  whatsapp text check (whatsapp is null or whatsapp ~ '^\+9665[0-9]{8}$'),
  working_hours text check (working_hours is null or char_length(working_hours) between 3 and 200),
  website text check (website is null or website ~ '^https://[a-z0-9.-]+\.[a-z]{2,}(/.*)?$'),
  updated_at timestamptz not null default now(),
  updated_by uuid
);

-- البريد العام المعتمد من المالك (الصفحة التعريفية) والنطاق؛ بقية الحقول يعبئها المالك.
insert into public.business_profile (id, email, website)
  values (true, 'info@nawaderalibil.com', 'https://nawaderalibil.com');

------------------------------------------------------------------------------
-- الموافقات: توسيع policy_consents إلى سجل الحساب والدفع
------------------------------------------------------------------------------

alter table public.policy_consents drop constraint policy_consents_pkey;

alter table public.policy_consents
  add column id bigint generated always as identity primary key,
  -- ACCOUNT: الموافقة عند التسجيل أو بعد تحديث جوهري. PAYMENT: قبل دفع رسوم إعلان.
  add column context text not null default 'ACCOUNT' check (context in ('ACCOUNT', 'PAYMENT')),
  -- قناة الموافقة؛ NULL للصفوف السابقة وللإصدارات القديمة من التطبيق.
  add column channel text check (channel in ('WEB', 'ANDROID', 'IOS')),
  -- مرجع الإعلان والسعر المعروض عند موافقة الدفع. بلا مفتاح أجنبي: حذف مسودة لم تنشر
  -- قط لا يتعطل بسبب سجل الموافقة، ويبقى السجل للإثبات.
  add column listing_id uuid,
  add column quoted_amount_halalas integer check (quoted_amount_halalas > 0),
  add column quoted_period_days integer check (quoted_period_days > 0),
  add constraint policy_consents_payment_fields check (
    (context = 'PAYMENT')
      = (listing_id is not null and quoted_amount_halalas is not null
         and quoted_period_days is not null));

-- موافقة حساب واحدة لكل مستخدم وإصدار (تكرار الطلب لا يغير تاريخها).
create unique index policy_consents_account_uniq
  on public.policy_consents (user_id, document_id) where context = 'ACCOUNT';
create index policy_consents_payment_idx
  on public.policy_consents (user_id, listing_id, accepted_at desc) where context = 'PAYMENT';

-- لا تعديل لسجل موافقة بعد إنشائه. الحذف يبقى ممكنًا مع حذف الحساب (cascade).
create trigger policy_consents_no_update
  before update on public.policy_consents
  for each row execute function private.forbid_change();

------------------------------------------------------------------------------
-- الدفع: إلزام الموافقة وربط الدفعة بإصدارات السياسات
------------------------------------------------------------------------------

alter table public.payment_settings
  add column require_policy_consent boolean not null default false;

-- لقطة الإصدارات الموافق عليها عند بدء الدفعة؛ لا تتغير بنشر إصدار أحدث.
alter table public.listing_payments
  add column policy_document_ids integer[],
  add column policy_accepted_at timestamptz;

------------------------------------------------------------------------------
-- الصلاحيات المباشرة: لا وصول للعميل إلى الجداول الجديدة؛ كل شيء عبر الدوال.
------------------------------------------------------------------------------

alter table public.policies enable row level security;
alter table public.policy_drafts enable row level security;
alter table public.business_profile enable row level security;

------------------------------------------------------------------------------
-- مساعدات المحتوى
------------------------------------------------------------------------------

-- نوع السياسة من نص؛ قيمة مجهولة = NOT_FOUND.
create function private.policy_kind_of(p_kind text)
returns public.policy_kind
language plpgsql
stable
set search_path = ''
as $$
declare
  v_kind public.policy_kind;
begin
  select p.kind into v_kind from public.policies p where p.kind::text = p_kind;
  if not found then
    perform private.raise_error('NOT_FOUND', pg_catalog.jsonb_build_object('resource', 'policy'));
  end if;
  return v_kind;
end;
$$;

-- مشكلات المحتوى المنسق (contracts/api/policy-content.md). p_publish يضيف منع العلامات
-- التي تنتظر الاستكمال [[...]].
create function private.policy_content_problems(p_content text, p_publish boolean)
returns text[]
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_problems text[] := array[]::text[];
  v_target text;
begin
  if p_content is null or char_length(btrim(p_content)) < 20 then
    return array['too_short'];
  end if;
  if char_length(p_content) > 100000 then
    v_problems := v_problems || 'too_long'::text;
  end if;
  if p_content ~ '[\x01-\x08\x0B\x0C\x0E-\x1F\x7F]' then
    v_problems := v_problems || 'control_chars'::text;
  end if;
  -- لا HTML: العارضات تهرّب كل شيء، والمنع هنا حماية إضافية من الالتباس وXSS.
  if p_content ~ '<[A-Za-z/!?]' then
    v_problems := v_problems || 'html_not_allowed'::text;
  end if;
  for v_target in
    select m[1] from pg_catalog.regexp_matches(p_content, '\]\(([^)]*)\)', 'g') as m
  loop
    if v_target !~ '^(https://[^[:space:]<>"]+|mailto:[^[:space:]<>"]+@[^[:space:]<>"]+|tel:\+?[0-9]{3,15}|/[a-z0-9/#?=&._-]*)$' then
      v_problems := v_problems || 'bad_link'::text;
      exit;
    end if;
  end loop;
  if p_publish and p_content ~ '\[\[[^]]*\]\]' then
    v_problems := v_problems || 'placeholders'::text;
  end if;
  return v_problems;
end;
$$;

-- نص عادي من المحتوى المنسق: للحقل body الذي تعرضه الإصدارات السابقة من التطبيق.
create function private.policy_plain_text(p_content text)
returns text
language sql
immutable
set search_path = ''
as $$
  select btrim(
    pg_catalog.regexp_replace(
    pg_catalog.regexp_replace(
    pg_catalog.regexp_replace(
    pg_catalog.regexp_replace(
    pg_catalog.regexp_replace(
    pg_catalog.regexp_replace(
      pg_catalog.replace(p_content, E'\r\n', E'\n'),
      '^#{2,3}[ \t]+', '', 'gn'),                          -- العناوين
      '\*\*([^*]+)\*\*', '\1', 'g'),                        -- العريض
      '\[([^]]+)\]\((mailto:|tel:)([^)]+)\)', '\1 (\3)', 'g'), -- روابط البريد والهاتف
      '\[([^]]+)\]\(([^)]+)\)', '\1 (\2)', 'g'),            -- بقية الروابط
      '^[ \t]*[-*][ \t]+', '• ', 'gn'),                     -- القوائم النقطية
      E'\n{3,}', E'\n\n', 'g'),
    E' \n\t')
$$;

-- الإصدار الساري: أحدث إصدار بلغ سريانه ولم يسحب، لسياسة غير مؤرشفة.
create or replace function private.current_policy_documents()
returns setof public.policy_documents
language sql
stable
set search_path = ''
as $$
  select distinct on (d.kind) d.*
  from public.policy_documents d
  join public.policies p on p.kind = d.kind and not p.is_archived
  where d.effective_at <= now() and d.withdrawn_at is null
  order by d.kind, d.version desc
$$;

-- أقدم إصدار تكفي الموافقة عليه (أو على أحدث منه): آخر إصدار سار يطلب إعادة الموافقة.
create function private.policy_consent_baseline(p_kind public.policy_kind)
returns integer
language sql
stable
set search_path = ''
as $$
  select coalesce(
    max(d.version) filter (where d.requires_reconsent),
    min(d.version))
  from public.policy_documents d
  where d.kind = p_kind and d.effective_at <= now() and d.withdrawn_at is null
$$;

-- النصوص التي تنتظر موافقة المستخدم: الشروط والخصوصية فقط (الإصدارات السابقة من التطبيق
-- تسمي أي نوع غير الخصوصية «شروط الاستخدام»). التعديل الشكلي (requires_reconsent = false)
-- لا يطلب موافقة جديدة ممن وافق على إصدار سابق مقبول.
create or replace function private.pending_policy_ids(p_user uuid)
returns integer[]
language sql
stable
set search_path = ''
as $$
  select coalesce(pg_catalog.array_agg(d.id order by d.kind), array[]::integer[])
  from private.current_policy_documents() d
  where d.kind in ('TERMS', 'PRIVACY')
    and not exists (
      select 1
      from public.policy_consents c
      join public.policy_documents cd on cd.id = c.document_id
      where c.user_id = p_user
        and cd.kind = d.kind
        and cd.version >= private.policy_consent_baseline(d.kind)
    )
$$;

-- إصدارا الشروط والدفع والاسترداد الساريان المطلوبان قبل الدفع (NULL إن نقص أحدهما).
create function private.payment_policy_ids()
returns integer[]
language sql
stable
set search_path = ''
as $$
  select case when pg_catalog.count(*) = 2
    then pg_catalog.array_agg(d.id order by d.kind) end
  from private.current_policy_documents() d
  where d.kind in ('TERMS', 'PAYMENT_REFUND')
$$;

-- بريد الموظف للعرض في اللوحة (حسابات الموظفين بالبريد).
create function private.staff_email(p_user uuid)
returns text
language sql
stable
set search_path = ''
as $$
  select u.email::text from auth.users u where u.id = p_user
$$;

create function private.policy_version_status(p_doc public.policy_documents)
returns text
language sql
stable
set search_path = ''
as $$
  select case
    when p_doc.withdrawn_at is not null then 'WITHDRAWN'
    when p_doc.effective_at > now() then 'SCHEDULED'
    when exists (select 1 from private.current_policy_documents() c where c.id = p_doc.id)
      then 'CURRENT'
    else 'SUPERSEDED'
  end
$$;

-- إصدار للوحة؛ p_full يضيف المحتوى.
create function private.policy_version_json(p_doc public.policy_documents, p_full boolean)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select pg_catalog.jsonb_build_object(
    'id', p_doc.id,
    'kind', p_doc.kind,
    'version', p_doc.version,
    'title', p_doc.title,
    'summary', p_doc.summary,
    'change_summary', p_doc.change_summary,
    'requires_reconsent', p_doc.requires_reconsent,
    'is_placeholder', p_doc.is_placeholder,
    'status', private.policy_version_status(p_doc),
    'published_at', p_doc.published_at,
    'effective_at', p_doc.effective_at,
    'published_by', p_doc.published_by,
    'published_by_email', private.staff_email(p_doc.published_by),
    'restored_from_id', p_doc.restored_from_id,
    'withdrawn_at', p_doc.withdrawn_at,
    'withdrawn_by', p_doc.withdrawn_by,
    'withdrawn_reason', p_doc.withdrawn_reason,
    'content_length', char_length(coalesce(p_doc.content, p_doc.body)))
  || case when p_full then pg_catalog.jsonb_build_object(
       'content', coalesce(p_doc.content, p_doc.body),
       'body', p_doc.body,
       'content_format', case when p_doc.content is null then 'PLAIN' else 'MARKDOWN' end)
     else '{}'::jsonb end
$$;

create function private.policy_draft_json(p_draft public.policy_drafts, p_full boolean)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select case when p_draft.kind is null then null else
    pg_catalog.jsonb_build_object(
      'kind', p_draft.kind,
      'title', p_draft.title,
      'summary', p_draft.summary,
      'change_summary', p_draft.change_summary,
      'requires_reconsent', p_draft.requires_reconsent,
      'based_on_id', p_draft.based_on_id,
      'restored_from_id', p_draft.restored_from_id,
      'lock_version', p_draft.lock_version,
      'created_at', p_draft.created_at,
      'created_by', p_draft.created_by,
      'updated_at', p_draft.updated_at,
      'updated_by', p_draft.updated_by,
      'updated_by_email', private.staff_email(p_draft.updated_by),
      'content_length', char_length(p_draft.content),
      'unresolved_placeholders', p_draft.content ~ '\[\[[^]]*\]\]' or p_draft.title ~ '\[\[')
    || case when p_full then pg_catalog.jsonb_build_object('content', p_draft.content)
       else '{}'::jsonb end
  end
$$;

-- ملخص سياسة لقائمة اللوحة.
create function private.policy_admin_json(p_policy public.policies)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
  v_current public.policy_documents;
  v_scheduled public.policy_documents;
  v_draft public.policy_drafts;
  v_last public.policy_documents;
begin
  select * into v_current from private.current_policy_documents() d where d.kind = p_policy.kind;
  select * into v_scheduled from public.policy_documents d
    where d.kind = p_policy.kind and d.withdrawn_at is null and d.effective_at > now()
    order by d.version desc limit 1;
  select * into v_draft from public.policy_drafts dr where dr.kind = p_policy.kind;
  select * into v_last from public.policy_documents d
    where d.kind = p_policy.kind order by d.version desc limit 1;

  return pg_catalog.jsonb_build_object(
    'kind', p_policy.kind,
    'slug', p_policy.slug,
    'name_ar', p_policy.name_ar,
    'public_path', '/' || p_policy.slug,
    'sort_order', p_policy.sort_order,
    'is_archived', p_policy.is_archived,
    'archived_at', p_policy.archived_at,
    'status', case
      when p_policy.is_archived then 'ARCHIVED'
      when v_current.id is not null then 'PUBLISHED'
      when v_scheduled.id is not null then 'SCHEDULED'
      else 'DRAFT' end,
    'current', case when v_current.id is null then null
      else private.policy_version_json(v_current, false) end,
    'scheduled', case when v_scheduled.id is null then null
      else private.policy_version_json(v_scheduled, false) end,
    'draft', private.policy_draft_json(v_draft, false),
    'latest_version', v_last.version,
    -- آخر تعديل: الأحدث بين حفظ المسودة ونشر آخر إصدار.
    'last_modified_at', greatest(v_draft.updated_at, v_last.published_at),
    'last_modified_by', case
      when v_draft.updated_at is not null
        and (v_last.published_at is null or v_draft.updated_at >= v_last.published_at)
        then v_draft.updated_by else v_last.published_by end,
    'last_modified_by_email', private.staff_email(case
      when v_draft.updated_at is not null
        and (v_last.published_at is null or v_draft.updated_at >= v_last.published_at)
        then v_draft.updated_by else v_last.published_by end));
end;
$$;

------------------------------------------------------------------------------
-- دوال الإدارة: القراءة (policies.view أو edit أو publish)
------------------------------------------------------------------------------

create function public.admin_list_policies()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_any_staff(
    array['policies.view', 'policies.edit', 'policies.publish', 'policies.consents.read']);
  return (
    select coalesce(pg_catalog.jsonb_agg(private.policy_admin_json(p) order by p.sort_order, p.kind),
      '[]'::jsonb)
    from public.policies p);
end;
$$;

create function public.admin_get_policy(p_kind text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_kind public.policy_kind;
  v_policy public.policies;
  v_draft public.policy_drafts;
  v_current public.policy_documents;
  v_scheduled public.policy_documents;
begin
  perform private.require_any_staff(array['policies.view', 'policies.edit', 'policies.publish']);
  v_kind := private.policy_kind_of(p_kind);
  select * into v_policy from public.policies p where p.kind = v_kind;
  select * into v_draft from public.policy_drafts dr where dr.kind = v_kind;
  select * into v_current from private.current_policy_documents() d where d.kind = v_kind;
  select * into v_scheduled from public.policy_documents d
    where d.kind = v_kind and d.withdrawn_at is null and d.effective_at > now()
    order by d.version desc limit 1;

  return private.policy_admin_json(v_policy) || pg_catalog.jsonb_build_object(
    'draft', private.policy_draft_json(v_draft, true),
    'current', case when v_current.id is null then null
      else private.policy_version_json(v_current, true) end,
    'scheduled', case when v_scheduled.id is null then null
      else private.policy_version_json(v_scheduled, true) end);
end;
$$;

create function public.admin_list_policy_versions(p_kind text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_kind public.policy_kind;
begin
  perform private.require_any_staff(array['policies.view', 'policies.edit', 'policies.publish']);
  v_kind := private.policy_kind_of(p_kind);
  return (
    select coalesce(pg_catalog.jsonb_agg(private.policy_version_json(d, false)
      order by d.version desc), '[]'::jsonb)
    from public.policy_documents d where d.kind = v_kind);
end;
$$;

create function public.admin_get_policy_version(p_document_id integer)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_doc public.policy_documents;
begin
  perform private.require_any_staff(array['policies.view', 'policies.edit', 'policies.publish']);
  select * into v_doc from public.policy_documents d where d.id = p_document_id;
  if not found then
    perform private.raise_error('NOT_FOUND', pg_catalog.jsonb_build_object('resource', 'policy_version'));
  end if;
  return private.policy_version_json(v_doc, true);
end;
$$;

------------------------------------------------------------------------------
-- دوال الإدارة: المسودات (policies.edit)
------------------------------------------------------------------------------

-- يحفظ مسودة السياسة. p_expected_lock_version: NULL لإنشاء مسودة جديدة، أو قفل المسودة
-- التي حررها الموظف؛ عدم التطابق = VERSION_CHANGED بتفاصيل المسودة الحالية.
create function public.admin_save_policy_draft(
  p_kind text,
  p_title text,
  p_content text,
  p_summary text default null,
  p_change_summary text default null,
  p_requires_reconsent boolean default false,
  p_expected_lock_version integer default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_staff('policies.edit');
  v_kind public.policy_kind := private.policy_kind_of(p_kind);
  v_title text := btrim(pg_catalog.regexp_replace(coalesce(p_title, ''), '\s+', ' ', 'g'));
  v_content text := pg_catalog.replace(coalesce(p_content, ''), E'\r\n', E'\n');
  v_summary text := nullif(btrim(coalesce(p_summary, '')), '');
  v_change text := nullif(btrim(coalesce(p_change_summary, '')), '');
  v_fields jsonb := '[]'::jsonb;
  v_problems text[];
  v_draft public.policy_drafts;
  v_current public.policy_documents;
begin
  if char_length(v_title) not between 3 and 120 or v_title ~ '[[:cntrl:]]' then
    v_fields := v_fields || '["p_title"]'::jsonb;
  end if;
  v_problems := private.policy_content_problems(v_content, false);
  if pg_catalog.cardinality(v_problems) > 0 then
    v_fields := v_fields || '["p_content"]'::jsonb;
  end if;
  if char_length(v_summary) > 300 or v_summary ~ '[[:cntrl:]]' then
    v_fields := v_fields || '["p_summary"]'::jsonb;
  end if;
  if char_length(v_change) > 1000 then
    v_fields := v_fields || '["p_change_summary"]'::jsonb;
  end if;
  if pg_catalog.jsonb_array_length(v_fields) > 0 then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object(
      'fields', v_fields, 'content_problems', pg_catalog.to_jsonb(v_problems)));
  end if;

  -- قفل السياسة يسلسل الحفظ والنشر المتزامنين للسياسة نفسها.
  perform 1 from public.policies p where p.kind = v_kind for update;
  select * into v_draft from public.policy_drafts dr where dr.kind = v_kind;

  if found then
    if p_expected_lock_version is distinct from v_draft.lock_version then
      perform private.raise_error('VERSION_CHANGED', pg_catalog.jsonb_build_object(
        'resource', 'policy_draft',
        'current_lock_version', v_draft.lock_version,
        'updated_at', v_draft.updated_at,
        'updated_by', v_draft.updated_by,
        'updated_by_email', private.staff_email(v_draft.updated_by)));
    end if;
    update public.policy_drafts dr set
      title = v_title, content = v_content, summary = v_summary, change_summary = v_change,
      requires_reconsent = coalesce(p_requires_reconsent, false),
      lock_version = dr.lock_version + 1, updated_at = now(), updated_by = v_uid
    where dr.kind = v_kind
    returning * into v_draft;
  else
    if p_expected_lock_version is not null then
      perform private.raise_error('VERSION_CHANGED', pg_catalog.jsonb_build_object(
        'resource', 'policy_draft', 'current_lock_version', null));
    end if;
    select * into v_current from private.current_policy_documents() d where d.kind = v_kind;
    insert into public.policy_drafts as dr (
      kind, title, content, summary, change_summary, requires_reconsent, based_on_id,
      created_by, updated_by)
    values (
      v_kind, v_title, v_content, v_summary, v_change, coalesce(p_requires_reconsent, false),
      v_current.id, v_uid, v_uid)
    returning * into v_draft;
  end if;

  perform private.audit(v_uid, 'policy.draft_saved', 'policy', v_kind::text,
    pg_catalog.jsonb_build_object(
      'lock_version', v_draft.lock_version,
      'content_length', char_length(v_draft.content),
      'requires_reconsent', v_draft.requires_reconsent));

  return private.policy_draft_json(v_draft, true);
end;
$$;

create function public.admin_discard_policy_draft(p_kind text, p_expected_lock_version integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_staff('policies.edit');
  v_kind public.policy_kind := private.policy_kind_of(p_kind);
  v_draft public.policy_drafts;
begin
  perform 1 from public.policies p where p.kind = v_kind for update;
  select * into v_draft from public.policy_drafts dr where dr.kind = v_kind;
  if not found then
    perform private.raise_error('NOT_FOUND', pg_catalog.jsonb_build_object('resource', 'policy_draft'));
  end if;
  if p_expected_lock_version is distinct from v_draft.lock_version then
    perform private.raise_error('VERSION_CHANGED', pg_catalog.jsonb_build_object(
      'resource', 'policy_draft', 'current_lock_version', v_draft.lock_version));
  end if;
  delete from public.policy_drafts dr where dr.kind = v_kind;
  perform private.audit(v_uid, 'policy.draft_discarded', 'policy', v_kind::text,
    pg_catalog.jsonb_build_object('lock_version', v_draft.lock_version));
  return pg_catalog.jsonb_build_object('kind', v_kind, 'discarded', true);
end;
$$;

-- ينسخ إصدارًا سابقًا إلى المسودة ليعتمد كإصدار جديد (لا يعدل الإصدار القديم ولا ينشر).
create function public.admin_restore_policy_version(
  p_document_id integer,
  p_expected_lock_version integer default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_staff('policies.edit');
  v_doc public.policy_documents;
  v_draft public.policy_drafts;
  v_current public.policy_documents;
begin
  select * into v_doc from public.policy_documents d where d.id = p_document_id;
  if not found then
    perform private.raise_error('NOT_FOUND', pg_catalog.jsonb_build_object('resource', 'policy_version'));
  end if;
  perform 1 from public.policies p where p.kind = v_doc.kind for update;
  select * into v_draft from public.policy_drafts dr where dr.kind = v_doc.kind;
  if found and p_expected_lock_version is distinct from v_draft.lock_version then
    perform private.raise_error('VERSION_CHANGED', pg_catalog.jsonb_build_object(
      'resource', 'policy_draft', 'current_lock_version', v_draft.lock_version));
  end if;
  if not found and p_expected_lock_version is not null then
    perform private.raise_error('VERSION_CHANGED', pg_catalog.jsonb_build_object(
      'resource', 'policy_draft', 'current_lock_version', null));
  end if;
  select * into v_current from private.current_policy_documents() d where d.kind = v_doc.kind;

  insert into public.policy_drafts as dr (
    kind, title, content, summary, change_summary, requires_reconsent, based_on_id,
    restored_from_id, created_by, updated_by)
  values (
    v_doc.kind, pg_catalog.left(v_doc.title, 120), coalesce(v_doc.content, v_doc.body),
    v_doc.summary, 'استعادة نص الإصدار ' || v_doc.version, false, v_current.id, v_doc.id,
    v_uid, v_uid)
  on conflict (kind) do update set
    title = excluded.title, content = excluded.content, summary = excluded.summary,
    change_summary = excluded.change_summary, requires_reconsent = false,
    based_on_id = excluded.based_on_id, restored_from_id = excluded.restored_from_id,
    lock_version = dr.lock_version + 1, updated_at = now(), updated_by = v_uid
  returning * into v_draft;

  perform private.audit(v_uid, 'policy.version_restored', 'policy', v_doc.kind::text,
    pg_catalog.jsonb_build_object('document_id', v_doc.id, 'version', v_doc.version,
      'lock_version', v_draft.lock_version));

  return private.policy_draft_json(v_draft, true);
end;
$$;

------------------------------------------------------------------------------
-- دوال الإدارة: الاعتماد والنشر (policies.publish)
------------------------------------------------------------------------------

-- يعتمد المسودة إصدارًا جديدًا غير قابل للتعديل. p_effective_at: NULL أو وقت مضى = سريان
-- فوري؛ وقت مستقبلي = جدولة (إصدار مجدول واحد لكل سياسة). ذري: قفل السياسة ثم الإصدار
-- التالي ثم حذف المسودة في معاملة واحدة.
create function public.admin_publish_policy(
  p_kind text,
  p_expected_lock_version integer,
  p_effective_at timestamptz default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_staff('policies.publish');
  v_kind public.policy_kind := private.policy_kind_of(p_kind);
  v_policy public.policies;
  v_draft public.policy_drafts;
  v_effective timestamptz := greatest(coalesce(p_effective_at, now()), now());
  v_latest public.policy_documents;
  v_problems text[];
  v_doc public.policy_documents;
  v_has_previous boolean;
begin
  select * into v_policy from public.policies p where p.kind = v_kind for update;
  if v_policy.is_archived then
    perform private.raise_error('INVALID_STATE', pg_catalog.jsonb_build_object('reason', 'archived'));
  end if;

  select * into v_draft from public.policy_drafts dr where dr.kind = v_kind;
  if not found then
    perform private.raise_error('INVALID_STATE', pg_catalog.jsonb_build_object('reason', 'no_draft'));
  end if;
  if p_expected_lock_version is distinct from v_draft.lock_version then
    perform private.raise_error('VERSION_CHANGED', pg_catalog.jsonb_build_object(
      'resource', 'policy_draft',
      'current_lock_version', v_draft.lock_version,
      'updated_at', v_draft.updated_at,
      'updated_by_email', private.staff_email(v_draft.updated_by)));
  end if;

  if p_effective_at is not null and p_effective_at > now() + interval '365 days' then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object(
      'fields', pg_catalog.jsonb_build_array('p_effective_at')));
  end if;

  if exists (select 1 from public.policy_documents d
             where d.kind = v_kind and d.withdrawn_at is null and d.effective_at > now()) then
    perform private.raise_error('INVALID_STATE', pg_catalog.jsonb_build_object(
      'reason', 'scheduled_exists'));
  end if;

  v_has_previous := exists (select 1 from public.policy_documents d
                            where d.kind = v_kind and d.withdrawn_at is null);
  v_problems := private.policy_content_problems(v_draft.content, true);
  if v_draft.title ~ '\[\[' then
    v_problems := v_problems || 'placeholders'::text;
  end if;
  if v_has_previous and v_draft.change_summary is null then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object(
      'fields', pg_catalog.jsonb_build_array('change_summary'), 'reason', 'change_summary_required'));
  end if;
  if pg_catalog.cardinality(v_problems) > 0 then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object(
      'fields', pg_catalog.jsonb_build_array('content'),
      'content_problems', pg_catalog.to_jsonb(v_problems)));
  end if;

  -- الإصدارات مرتبة زمنيًا كما هي مرتبة برقمها: لا سريان قبل آخر إصدار قائم.
  select * into v_latest from public.policy_documents d
    where d.kind = v_kind and d.withdrawn_at is null order by d.version desc limit 1;
  if v_latest.id is not null and v_effective < v_latest.effective_at then
    v_effective := v_latest.effective_at;
  end if;

  insert into public.policy_documents (
    kind, version, title, body, is_placeholder, published_at, summary, content,
    change_summary, requires_reconsent, effective_at, published_by, restored_from_id)
  values (
    v_kind,
    coalesce((select max(d.version) from public.policy_documents d where d.kind = v_kind), 0) + 1,
    v_draft.title,
    private.policy_plain_text(v_draft.content),
    false,
    now(),
    v_draft.summary,
    v_draft.content,
    v_draft.change_summary,
    -- أول إصدار حقيقي بعد نص مؤقت يطلب الموافقة دائمًا.
    v_draft.requires_reconsent or not v_has_previous
      or coalesce(v_latest.is_placeholder, false),
    v_effective,
    v_uid,
    v_draft.restored_from_id)
  returning * into v_doc;

  delete from public.policy_drafts dr where dr.kind = v_kind;

  perform private.audit(v_uid,
    case when v_doc.effective_at > now() then 'policy.scheduled' else 'policy.published' end,
    'policy', v_kind::text,
    pg_catalog.jsonb_build_object(
      'document_id', v_doc.id, 'version', v_doc.version,
      'effective_at', v_doc.effective_at, 'requires_reconsent', v_doc.requires_reconsent,
      'restored_from_id', v_doc.restored_from_id),
    null, v_doc.change_summary);

  return private.policy_version_json(v_doc, true);
end;
$$;

-- يسحب إصدارًا مجدولًا قبل سريانه؛ يعاد نصه إلى المسودة إن لم توجد مسودة.
create function public.admin_cancel_scheduled_policy(
  p_document_id integer,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_staff('policies.publish');
  v_doc public.policy_documents;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_restored boolean := false;
begin
  if char_length(v_reason) > 500 then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object(
      'fields', pg_catalog.jsonb_build_array('p_reason')));
  end if;
  select * into v_doc from public.policy_documents d where d.id = p_document_id;
  if not found then
    perform private.raise_error('NOT_FOUND', pg_catalog.jsonb_build_object('resource', 'policy_version'));
  end if;
  perform 1 from public.policies p where p.kind = v_doc.kind for update;
  select * into v_doc from public.policy_documents d where d.id = p_document_id for update;
  if v_doc.withdrawn_at is not null or v_doc.effective_at <= now() then
    perform private.raise_error('INVALID_STATE', pg_catalog.jsonb_build_object(
      'reason', 'not_scheduled', 'status', private.policy_version_status(v_doc)));
  end if;

  update public.policy_documents d set
    withdrawn_at = now(), withdrawn_by = v_uid, withdrawn_reason = v_reason
  where d.id = v_doc.id
  returning * into v_doc;

  if not exists (select 1 from public.policy_drafts dr where dr.kind = v_doc.kind) then
    insert into public.policy_drafts (
      kind, title, content, summary, change_summary, requires_reconsent, based_on_id,
      restored_from_id, created_by, updated_by)
    select v_doc.kind, v_doc.title, coalesce(v_doc.content, v_doc.body), v_doc.summary,
      v_doc.change_summary, v_doc.requires_reconsent, c.id, v_doc.restored_from_id, v_uid, v_uid
    from (select null::integer as id) z
    left join private.current_policy_documents() c on c.kind = v_doc.kind;
    v_restored := true;
  end if;

  perform private.audit(v_uid, 'policy.schedule_cancelled', 'policy', v_doc.kind::text,
    pg_catalog.jsonb_build_object('document_id', v_doc.id, 'version', v_doc.version,
      'returned_to_draft', v_restored),
    null, v_reason);

  return private.policy_version_json(v_doc, false)
    || pg_catalog.jsonb_build_object('returned_to_draft', v_restored);
end;
$$;

create function public.admin_set_policy_archived(
  p_kind text,
  p_archived boolean,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_staff('policies.publish');
  v_kind public.policy_kind := private.policy_kind_of(p_kind);
  v_policy public.policies;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if p_archived is null or char_length(v_reason) > 500 then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object(
      'fields', pg_catalog.jsonb_build_array(case when p_archived is null
        then 'p_archived' else 'p_reason' end)));
  end if;
  if p_archived and v_kind in ('TERMS', 'PRIVACY', 'PAYMENT_REFUND') then
    perform private.raise_error('INVALID_STATE', pg_catalog.jsonb_build_object(
      'reason', 'required_policy'));
  end if;
  select * into v_policy from public.policies p where p.kind = v_kind for update;
  if v_policy.is_archived = p_archived then
    return private.policy_admin_json(v_policy);
  end if;
  update public.policies p set
    is_archived = p_archived,
    archived_at = case when p_archived then now() end,
    archived_by = case when p_archived then v_uid end
  where p.kind = v_kind
  returning * into v_policy;
  perform private.audit(v_uid,
    case when p_archived then 'policy.archived' else 'policy.unarchived' end,
    'policy', v_kind::text, '{}'::jsonb, null, v_reason);
  return private.policy_admin_json(v_policy);
end;
$$;

------------------------------------------------------------------------------
-- دوال الإدارة: الموافقات (policies.consents.read)
------------------------------------------------------------------------------

create function public.admin_policy_consent_stats()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_users integer;
begin
  perform private.require_staff('policies.consents.read');
  select count(*) into v_users from public.profiles;
  return pg_catalog.jsonb_build_object(
    'generated_at', now(),
    'profiles_total', v_users,
    'require_payment_consent',
      (select s.require_policy_consent from public.payment_settings s where s.id),
    'items', coalesce((
      select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'kind', d.kind,
        'document_id', d.id,
        'version', d.version,
        'account_consent_required', d.kind in ('TERMS', 'PRIVACY'),
        'baseline_version', private.policy_consent_baseline(d.kind),
        'account_consents_current', (
          select count(*) from public.policy_consents c
          where c.document_id = d.id and c.context = 'ACCOUNT'),
        -- من وافق على الإصدار الأساس أو أحدث منه (للشروط والخصوصية).
        'users_satisfied', case when d.kind in ('TERMS', 'PRIVACY') then (
          select count(distinct c.user_id) from public.policy_consents c
          join public.policy_documents cd on cd.id = c.document_id
          where cd.kind = d.kind and cd.version >= private.policy_consent_baseline(d.kind)) end,
        'payment_acceptances_30d', (
          select count(*) from public.policy_consents c
          where c.document_id = d.id and c.context = 'PAYMENT'
            and c.accepted_at > now() - interval '30 days'),
        'payment_acceptances_total', (
          select count(*) from public.policy_consents c
          where c.document_id = d.id and c.context = 'PAYMENT'))
        order by d.kind)
      from private.current_policy_documents() d), '[]'::jsonb));
end;
$$;

-- سجل الموافقات، الأحدث أولًا، بمؤشر id. لا يعرض رقم الهاتف.
create function public.admin_list_policy_consents(
  p_document_id integer default null,
  p_user_id uuid default null,
  p_context text default null,
  p_limit integer default 50,
  p_before_id bigint default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 200);
begin
  perform private.require_staff('policies.consents.read');
  if p_context is not null and p_context not in ('ACCOUNT', 'PAYMENT') then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object(
      'fields', pg_catalog.jsonb_build_array('p_context')));
  end if;
  return (
    select coalesce(pg_catalog.jsonb_agg(row_json order by id desc), '[]'::jsonb)
    from (
      select c.id, pg_catalog.jsonb_build_object(
        'id', c.id,
        'user_id', c.user_id,
        'user_display_name', pr.display_name,
        'document_id', c.document_id,
        'kind', d.kind,
        'version', d.version,
        'accepted_at', c.accepted_at,
        'context', c.context,
        'channel', c.channel,
        'listing_id', c.listing_id,
        'quoted_amount_halalas', c.quoted_amount_halalas,
        'quoted_period_days', c.quoted_period_days) as row_json
      from public.policy_consents c
      join public.policy_documents d on d.id = c.document_id
      left join public.profiles pr on pr.id = c.user_id
      where (p_document_id is null or c.document_id = p_document_id)
        and (p_user_id is null or c.user_id = p_user_id)
        and (p_context is null or c.context = p_context)
        and (p_before_id is null or c.id < p_before_id)
      order by c.id desc
      limit v_limit
    ) t);
end;
$$;

------------------------------------------------------------------------------
-- بيانات المنشأة
------------------------------------------------------------------------------

create function private.business_profile_json(p_public boolean)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select case when p_public then
    pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
      'platform_name', b.platform_name, 'legal_name', b.legal_name, 'trade_name', b.trade_name,
      'cr_number', b.cr_number, 'unified_number', b.unified_number, 'vat_number', b.vat_number,
      'national_address', b.national_address, 'email', b.email, 'phone', b.phone,
      'whatsapp', b.whatsapp, 'working_hours', b.working_hours, 'website', b.website))
  else
    pg_catalog.jsonb_build_object(
      'platform_name', b.platform_name, 'legal_name', b.legal_name, 'trade_name', b.trade_name,
      'cr_number', b.cr_number, 'unified_number', b.unified_number, 'vat_number', b.vat_number,
      'national_address', b.national_address, 'email', b.email, 'phone', b.phone,
      'whatsapp', b.whatsapp, 'working_hours', b.working_hours, 'website', b.website,
      'updated_at', b.updated_at, 'updated_by', b.updated_by,
      'updated_by_email', private.staff_email(b.updated_by))
  end
  from public.business_profile b where b.id
$$;

create function public.admin_get_business_profile()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_any_staff(array['policies.view', 'policies.edit', 'policies.publish']);
  return private.business_profile_json(false);
end;
$$;

-- يحدّث بيانات المنشأة. p_profile: الحقول كاملة (الفارغ = حذف الحقل). p_expected_updated_at
-- يمنع الكتابة فوق تعديل متزامن.
create function public.admin_update_business_profile(
  p_profile jsonb,
  p_expected_updated_at timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_staff('policies.publish');
  v_before public.business_profile;
  v_fields jsonb := '[]'::jsonb;
  v_key text;
  v_val text;
  v_new public.business_profile;
begin
  if p_profile is null or pg_catalog.jsonb_typeof(p_profile) <> 'object' then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object(
      'fields', pg_catalog.jsonb_build_array('p_profile')));
  end if;
  select * into v_before from public.business_profile b where b.id for update;
  if p_expected_updated_at is distinct from v_before.updated_at then
    perform private.raise_error('VERSION_CHANGED', pg_catalog.jsonb_build_object(
      'resource', 'business_profile', 'updated_at', v_before.updated_at));
  end if;

  v_new := v_before;
  for v_key in select pg_catalog.jsonb_object_keys(p_profile) loop
    if v_key not in ('platform_name', 'legal_name', 'trade_name', 'cr_number', 'unified_number',
                     'vat_number', 'national_address', 'email', 'phone', 'whatsapp',
                     'working_hours', 'website') then
      v_fields := v_fields || pg_catalog.to_jsonb(v_key);
      continue;
    end if;
    if pg_catalog.jsonb_typeof(p_profile -> v_key) not in ('string', 'null') then
      v_fields := v_fields || pg_catalog.to_jsonb(v_key);
      continue;
    end if;
    v_val := nullif(btrim(pg_catalog.regexp_replace(coalesce(p_profile ->> v_key, ''), '\s+', ' ', 'g')), '');
    if v_key in ('cr_number', 'unified_number', 'vat_number', 'phone', 'whatsapp') and v_val is not null then
      v_val := pg_catalog.translate(pg_catalog.replace(v_val, ' ', ''), '٠١٢٣٤٥٦٧٨٩', '0123456789');
    end if;
    if v_key = 'email' and v_val is not null then
      v_val := pg_catalog.lower(v_val);
    end if;
    case v_key
      when 'platform_name' then
        if v_val is null or char_length(v_val) not between 2 and 80 then
          v_fields := v_fields || pg_catalog.to_jsonb(v_key);
        else v_new.platform_name := v_val; end if;
      when 'legal_name' then
        if char_length(v_val) not between 2 and 200 then v_fields := v_fields || pg_catalog.to_jsonb(v_key);
        else v_new.legal_name := v_val; end if;
      when 'trade_name' then
        if char_length(v_val) not between 2 and 200 then v_fields := v_fields || pg_catalog.to_jsonb(v_key);
        else v_new.trade_name := v_val; end if;
      when 'cr_number' then
        if v_val !~ '^[0-9]{10}$' then v_fields := v_fields || pg_catalog.to_jsonb(v_key);
        else v_new.cr_number := v_val; end if;
      when 'unified_number' then
        if v_val !~ '^7[0-9]{9}$' then v_fields := v_fields || pg_catalog.to_jsonb(v_key);
        else v_new.unified_number := v_val; end if;
      when 'vat_number' then
        if v_val !~ '^3[0-9]{13}3$' then v_fields := v_fields || pg_catalog.to_jsonb(v_key);
        else v_new.vat_number := v_val; end if;
      when 'national_address' then
        if char_length(v_val) not between 5 and 300 then v_fields := v_fields || pg_catalog.to_jsonb(v_key);
        else v_new.national_address := v_val; end if;
      when 'email' then
        if v_val !~* '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$' then v_fields := v_fields || pg_catalog.to_jsonb(v_key);
        else v_new.email := v_val; end if;
      when 'phone' then
        if v_val !~ '^\+?[0-9]{7,15}$' then v_fields := v_fields || pg_catalog.to_jsonb(v_key);
        else v_new.phone := v_val; end if;
      when 'whatsapp' then
        if v_val !~ '^\+9665[0-9]{8}$' then v_fields := v_fields || pg_catalog.to_jsonb(v_key);
        else v_new.whatsapp := v_val; end if;
      when 'working_hours' then
        if char_length(v_val) not between 3 and 200 then v_fields := v_fields || pg_catalog.to_jsonb(v_key);
        else v_new.working_hours := v_val; end if;
      when 'website' then
        if v_val !~ '^https://[a-z0-9.-]+\.[a-z]{2,}(/.*)?$' then v_fields := v_fields || pg_catalog.to_jsonb(v_key);
        else v_new.website := v_val; end if;
    end case;
    -- القيمة الفارغة تحذف الحقل الاختياري (المقارنات أعلاه مع NULL لا تضيف خطأ).
    if v_val is null and v_key <> 'platform_name' then
      case v_key
        when 'legal_name' then v_new.legal_name := null;
        when 'trade_name' then v_new.trade_name := null;
        when 'cr_number' then v_new.cr_number := null;
        when 'unified_number' then v_new.unified_number := null;
        when 'vat_number' then v_new.vat_number := null;
        when 'national_address' then v_new.national_address := null;
        when 'email' then v_new.email := null;
        when 'phone' then v_new.phone := null;
        when 'whatsapp' then v_new.whatsapp := null;
        when 'working_hours' then v_new.working_hours := null;
        when 'website' then v_new.website := null;
      end case;
    end if;
  end loop;

  if pg_catalog.jsonb_array_length(v_fields) > 0 then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object('fields', v_fields));
  end if;

  update public.business_profile b set
    platform_name = v_new.platform_name, legal_name = v_new.legal_name,
    trade_name = v_new.trade_name, cr_number = v_new.cr_number,
    unified_number = v_new.unified_number, vat_number = v_new.vat_number,
    national_address = v_new.national_address, email = v_new.email, phone = v_new.phone,
    whatsapp = v_new.whatsapp, working_hours = v_new.working_hours, website = v_new.website,
    updated_at = now(), updated_by = v_uid
  where b.id;

  perform private.audit(v_uid, 'business_profile.updated', 'business_profile', null,
    pg_catalog.jsonb_build_object(
      'changed', (
        select coalesce(pg_catalog.jsonb_agg(k order by k), '[]'::jsonb)
        from pg_catalog.jsonb_object_keys(p_profile) k
        where (pg_catalog.to_jsonb(v_before) -> k) is distinct from (pg_catalog.to_jsonb(v_new) -> k))));

  return private.business_profile_json(false);
end;
$$;

------------------------------------------------------------------------------
-- إلزام الموافقة قبل الدفع (settings.manage)
------------------------------------------------------------------------------

create or replace function private.payment_settings_json()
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
    'require_policy_consent', s.require_policy_consent,
    'updated_at', s.updated_at)
  from public.payment_settings s
  where s.id
$$;

-- التفعيل يشترط إصدارين ساريين غير مؤقتين للشروط وسياسة الدفع والاسترداد. يُفعّل بعد صدور
-- تطبيق يسجل الموافقة؛ الإصدار السابق من التطبيق لا يستطيع الدفع بعده.
create function public.admin_set_payment_policy_consent(
  p_required boolean,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_staff('settings.manage');
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_before boolean;
begin
  if p_required is null or char_length(v_note) > 500 then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object(
      'fields', pg_catalog.jsonb_build_array(case when p_required is null
        then 'p_required' else 'p_note' end)));
  end if;
  if p_required and (
    private.payment_policy_ids() is null
    or exists (select 1 from private.current_policy_documents() d
               where d.kind in ('TERMS', 'PAYMENT_REFUND') and d.is_placeholder))
  then
    perform private.raise_error('INVALID_STATE', pg_catalog.jsonb_build_object(
      'reason', 'payment_policies_not_published'));
  end if;
  select s.require_policy_consent into v_before from public.payment_settings s where s.id for update;
  update public.payment_settings s set require_policy_consent = p_required, updated_at = now()
    where s.id;
  perform private.audit(v_uid, 'payment.policy_consent_updated', 'payment_settings', null,
    pg_catalog.jsonb_build_object('from', v_before, 'to', p_required), null, v_note);
  return private.payment_settings_json();
end;
$$;

------------------------------------------------------------------------------
-- الدوال العامة (زائر ومستخدم)
------------------------------------------------------------------------------

-- مركز السياسات: السياسات المنشورة السارية وحدها، دون المسودات والمجدولة والمؤرشفة.
create function public.get_public_policies()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'kind', d.kind,
      'slug', p.slug,
      'name_ar', p.name_ar,
      'document_id', d.id,
      'version', d.version,
      'title', d.title,
      'summary', d.summary,
      'effective_at', d.effective_at,
      'published_at', d.published_at,
      'is_placeholder', d.is_placeholder)
    order by p.sort_order, p.kind), '[]'::jsonb)
  from private.current_policy_documents() d
  join public.policies p on p.kind = d.kind
$$;

comment on function public.get_public_policies() is
  'قائمة السياسات المنشورة السارية للمركز العام والتطبيق، دون المحتوى.';

-- سياسة منشورة سارية بمسارها العام. غير الموجودة أو المؤرشفة أو التي لم تسر بعد = NOT_FOUND.
create function public.get_public_policy(p_slug text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_policy public.policies;
  v_doc public.policy_documents;
begin
  select * into v_policy from public.policies p where p.slug = p_slug and not p.is_archived;
  if found then
    select * into v_doc from private.current_policy_documents() d where d.kind = v_policy.kind;
  end if;
  if v_doc.id is null then
    perform private.raise_error('NOT_FOUND', pg_catalog.jsonb_build_object('resource', 'policy'));
  end if;
  return pg_catalog.jsonb_build_object(
    'kind', v_doc.kind,
    'slug', v_policy.slug,
    'name_ar', v_policy.name_ar,
    'document_id', v_doc.id,
    'version', v_doc.version,
    'title', v_doc.title,
    'summary', v_doc.summary,
    'content', coalesce(v_doc.content, v_doc.body),
    'content_format', case when v_doc.content is null then 'PLAIN' else 'MARKDOWN' end,
    'body', v_doc.body,
    'change_summary', v_doc.change_summary,
    'effective_at', v_doc.effective_at,
    'published_at', v_doc.published_at,
    'is_placeholder', v_doc.is_placeholder);
end;
$$;

comment on function public.get_public_policy(text) is
  'النص الساري لسياسة بمسارها العام (terms، privacy، refund-policy، advertising-policy، contact، account-deletion).';

create function public.get_business_profile()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select private.business_profile_json(true)
$$;

comment on function public.get_business_profile() is
  'بيانات المنشأة المعبأة فقط (الحقول الفارغة لا تظهر).';

-- ما يعرض قبل الدفع: السعر والمدة من إعدادات الدفع، والتجديد يدوي، وإصدارا الشروط وسياسة
-- الدفع والاسترداد الساريان، وهل الموافقة إلزامية في الخادم.
create function public.get_payment_terms()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select pg_catalog.jsonb_build_object(
    'amount_halalas', s.amount_halalas,
    'currency', 'SAR',
    'period_days', s.period_days,
    'renewal', 'MANUAL',
    'enforce_payment', s.enforce_payment,
    'consent_required', s.require_policy_consent,
    'consent_valid_minutes', 60,
    'policies', coalesce((
      select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
          'kind', d.kind, 'slug', p.slug, 'document_id', d.id, 'version', d.version,
          'title', d.title, 'is_placeholder', d.is_placeholder)
        order by p.sort_order)
      from private.current_policy_documents() d
      join public.policies p on p.kind = d.kind
      where d.kind in ('TERMS', 'PAYMENT_REFUND')), '[]'::jsonb),
    'policies_complete', private.payment_policy_ids() is not null)
  from public.payment_settings s
  where s.id
$$;

comment on function public.get_payment_terms() is
  'شروط الدفع المعروضة قبل الدفع: المبلغ بالهللات والمدة والتجديد اليدوي وإصدارا الشروط والاسترداد.';

-- يسجل موافقة المالك على الشروط وسياسة الدفع والاسترداد قبل دفع رسوم إعلان، بالسعر والمدة
-- اللذين عرضا له. يرفض إن تغير الإصدار أو السعر (POLICIES_NOT_ACCEPTED بالقيم الحالية)
-- فيعرض التطبيق المحدث ويطلب التأكيد مجددًا. الموافقة صالحة 60 دقيقة لبدء الدفعة.
create function public.accept_payment_policies(
  p_listing_id uuid,
  p_document_ids integer[],
  p_amount_halalas integer,
  p_period_days integer,
  p_channel text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_user();
  v_listing public.listings;
  v_settings public.payment_settings;
  v_required integer[] := private.payment_policy_ids();
  v_sent integer[];
  v_recent integer;
  v_now timestamptz := now();
begin
  if p_channel is not null and p_channel not in ('WEB', 'ANDROID', 'IOS') then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object(
      'fields', pg_catalog.jsonb_build_array('p_channel')));
  end if;
  if exists (select 1 from public.profiles p where p.id = v_uid and p.status <> 'ACTIVE') then
    perform private.raise_error('ACCOUNT_SUSPENDED');
  end if;
  select * into v_listing from public.listings l
    where l.id = p_listing_id and l.owner_id = v_uid and l.deleted_at is null;
  if not found then
    perform private.raise_error('NOT_FOUND', pg_catalog.jsonb_build_object('resource', 'listing'));
  end if;
  if v_listing.status not in ('DRAFT', 'PUBLISHED', 'ARCHIVED') then
    perform private.raise_error('INVALID_STATE', pg_catalog.jsonb_build_object(
      'status', v_listing.status));
  end if;
  if v_required is null then
    perform private.raise_error('INVALID_STATE', pg_catalog.jsonb_build_object(
      'reason', 'payment_policies_not_published'));
  end if;

  select * into v_settings from public.payment_settings s where s.id;
  select coalesce(pg_catalog.array_agg(distinct t.id order by t.id), array[]::integer[])
    into v_sent from pg_catalog.unnest(p_document_ids) as t (id) where t.id is not null;

  if v_sent is distinct from (select pg_catalog.array_agg(x order by x) from pg_catalog.unnest(v_required) x)
    or p_amount_halalas is distinct from v_settings.amount_halalas
    or p_period_days is distinct from v_settings.period_days
  then
    perform private.raise_error('POLICIES_NOT_ACCEPTED', pg_catalog.jsonb_build_object(
      'document_ids', pg_catalog.to_jsonb(v_required),
      'context', 'PAYMENT',
      'reason', case when v_sent is distinct from
          (select pg_catalog.array_agg(x order by x) from pg_catalog.unnest(v_required) x)
        then 'policy_changed' else 'price_changed' end,
      'amount_halalas', v_settings.amount_halalas,
      'currency', 'SAR',
      'period_days', v_settings.period_days));
  end if;

  -- حد لسجل الموافقات: 20 موافقة دفع في الساعة للمستخدم.
  select count(distinct c.accepted_at) into v_recent from public.policy_consents c
    where c.user_id = v_uid and c.context = 'PAYMENT' and c.accepted_at > v_now - interval '1 hour';
  if v_recent >= 20 then
    perform private.raise_error('RATE_LIMITED', pg_catalog.jsonb_build_object(
      'limit', 20, 'window_hours', 1));
  end if;

  insert into public.policy_consents (
    user_id, document_id, accepted_at, context, channel, listing_id,
    quoted_amount_halalas, quoted_period_days)
  select v_uid, x, v_now, 'PAYMENT', p_channel, p_listing_id,
    v_settings.amount_halalas, v_settings.period_days
  from pg_catalog.unnest(v_required) x;

  return pg_catalog.jsonb_build_object(
    'listing_id', p_listing_id,
    'accepted_at', v_now,
    'valid_until', v_now + interval '60 minutes',
    'amount_halalas', v_settings.amount_halalas,
    'currency', 'SAR',
    'period_days', v_settings.period_days,
    'document_ids', pg_catalog.to_jsonb(v_required));
end;
$$;

comment on function public.accept_payment_policies(uuid, integer[], integer, integer, text) is
  'موافقة المالك قبل الدفع على إصداري الشروط والدفع والاسترداد الساريين بالسعر والمدة المعروضين؛ صالحة 60 دقيقة.';

-- accept_policies بقناة اختيارية (الاستدعاء القديم بالوسيط الواحد يعمل كما كان).
drop function public.accept_policies(integer[]);

create function public.accept_policies(p_document_ids integer[], p_channel text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_user();
begin
  if p_channel is not null and p_channel not in ('WEB', 'ANDROID', 'IOS') then
    perform private.raise_error('VALIDATION_FAILED', pg_catalog.jsonb_build_object(
      'fields', pg_catalog.jsonb_build_array('p_channel')));
  end if;
  -- تقبل الموافقة على النصوص السارية فقط.
  if p_document_ids is null
    or pg_catalog.cardinality(p_document_ids) = 0
    or exists (
      select 1 from pg_catalog.unnest(p_document_ids) as t (id)
      where t.id is null
        or t.id not in (select d.id from private.current_policy_documents() d)
    )
  then
    perform private.raise_error(
      'VALIDATION_FAILED',
      pg_catalog.jsonb_build_object('fields', pg_catalog.jsonb_build_array('document_ids'))
    );
  end if;

  insert into public.policy_consents (user_id, document_id, context, channel)
  select v_uid, t.id, 'ACCOUNT', p_channel
  from (select distinct id from pg_catalog.unnest(p_document_ids) as u (id)) t
  on conflict (user_id, document_id) where context = 'ACCOUNT' do nothing;

  return private.account_json(v_uid);
end;
$$;

comment on function public.accept_policies(integer[], text) is
  'تسجيل موافقة صاحب الجلسة على نصوص سارية، بقناة اختيارية (WEB|ANDROID|IOS). تكرار الطلب لا يغير تاريخ الموافقة.';

-- النصوص السارية للشروط والخصوصية (العقد السابق كما هو: النوعان وحقل body نصًا عاديًا).
create or replace function public.get_current_policies()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(pg_catalog.jsonb_agg(
    pg_catalog.jsonb_build_object(
      'id', d.id, 'kind', d.kind, 'version', d.version, 'title', d.title,
      'body', d.body, 'is_placeholder', d.is_placeholder, 'published_at', d.published_at)
    order by d.kind), '[]'::jsonb)
  from private.current_policy_documents() d
  where d.kind in ('TERMS', 'PRIVACY')
$$;

------------------------------------------------------------------------------
-- begin_listing_payment: التحقق من موافقة الدفع وربط الدفعة بإصدارات السياسات
------------------------------------------------------------------------------

-- مطابقة لتعريف in_app_payments مع إضافة: موافقة دفع حديثة (60 دقيقة) على الإصدارين
-- الساريين بالسعر والمدة الحاليين. إلزامية حين require_policy_consent؛ وإلا تربط إن وجدت.
create or replace function public.begin_listing_payment(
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
  v_required integer[];
  v_accepted_at timestamptz;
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

  select * into v_settings from public.payment_settings;
  v_required := private.payment_policy_ids();
  if v_required is not null then
    select c.accepted_at into v_accepted_at
    from public.policy_consents c
    where c.user_id = p_user and c.context = 'PAYMENT' and c.listing_id = p_listing_id
      and c.accepted_at > now() - interval '60 minutes'
      and c.quoted_amount_halalas = v_settings.amount_halalas
      and c.quoted_period_days = v_settings.period_days
      and c.document_id = any (v_required)
    group by c.accepted_at
    having pg_catalog.array_agg(distinct c.document_id) @> v_required
    order by c.accepted_at desc
    limit 1;
  end if;
  if v_settings.require_policy_consent and v_accepted_at is null then
    perform private.raise_error('POLICIES_NOT_ACCEPTED', pg_catalog.jsonb_build_object(
      'document_ids', coalesce(pg_catalog.to_jsonb(v_required), '[]'::jsonb),
      'context', 'PAYMENT',
      'reason', 'missing',
      'amount_halalas', v_settings.amount_halalas,
      'currency', 'SAR',
      'period_days', v_settings.period_days));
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

  insert into public.listing_payments (
    listing_id, owner_id, amount_halalas, period_days, policy_document_ids, policy_accepted_at)
    values (
      p_listing_id, p_user, v_settings.amount_halalas, v_settings.period_days,
      case when v_accepted_at is not null then v_required end, v_accepted_at)
    returning * into v_payment;

  return pg_catalog.jsonb_build_object(
    'payment_id', v_payment.id, 'amount_halalas', v_payment.amount_halalas,
    'period_days', v_payment.period_days, 'checkout_url', null, 'reused', false);
end;
$$;

comment on function public.begin_listing_payment(uuid, uuid, boolean) is
  'service_role فقط: يبدأ دفعة اشتراك لإعلان المالك؛ وفي مسار الفاتورة (p_direct=false) يعيد دفعة حديثة قائمة. حد 10 دفعات/ساعة للمستخدم. يتحقق من موافقة الدفع حين require_policy_consent ويحفظ الإصدارات الموافق عليها.';

------------------------------------------------------------------------------
-- المنح
------------------------------------------------------------------------------

-- لا تنفيذ افتراضي للعامة على الدوال الجديدة؛ المنح صريح.
revoke execute on function
  private.require_any_staff(text[]),
  private.policy_documents_guard(),
  private.policy_kind_of(text),
  private.policy_content_problems(text, boolean),
  private.policy_plain_text(text),
  private.policy_consent_baseline(public.policy_kind),
  private.payment_policy_ids(),
  private.staff_email(uuid),
  private.policy_version_status(public.policy_documents),
  private.policy_version_json(public.policy_documents, boolean),
  private.policy_draft_json(public.policy_drafts, boolean),
  private.policy_admin_json(public.policies),
  private.business_profile_json(boolean)
from public;

revoke execute on function
  public.admin_list_policies(),
  public.admin_get_policy(text),
  public.admin_list_policy_versions(text),
  public.admin_get_policy_version(integer),
  public.admin_save_policy_draft(text, text, text, text, text, boolean, integer),
  public.admin_discard_policy_draft(text, integer),
  public.admin_restore_policy_version(integer, integer),
  public.admin_publish_policy(text, integer, timestamptz),
  public.admin_cancel_scheduled_policy(integer, text),
  public.admin_set_policy_archived(text, boolean, text),
  public.admin_policy_consent_stats(),
  public.admin_list_policy_consents(integer, uuid, text, integer, bigint),
  public.admin_get_business_profile(),
  public.admin_update_business_profile(jsonb, timestamptz),
  public.admin_set_payment_policy_consent(boolean, text),
  public.get_public_policies(),
  public.get_public_policy(text),
  public.get_business_profile(),
  public.get_payment_terms(),
  public.accept_payment_policies(uuid, integer[], integer, integer, text),
  public.accept_policies(integer[], text)
from public, anon;

grant execute on function
  public.admin_list_policies(),
  public.admin_get_policy(text),
  public.admin_list_policy_versions(text),
  public.admin_get_policy_version(integer),
  public.admin_save_policy_draft(text, text, text, text, text, boolean, integer),
  public.admin_discard_policy_draft(text, integer),
  public.admin_restore_policy_version(integer, integer),
  public.admin_publish_policy(text, integer, timestamptz),
  public.admin_cancel_scheduled_policy(integer, text),
  public.admin_set_policy_archived(text, boolean, text),
  public.admin_policy_consent_stats(),
  public.admin_list_policy_consents(integer, uuid, text, integer, bigint),
  public.admin_get_business_profile(),
  public.admin_update_business_profile(jsonb, timestamptz),
  public.admin_set_payment_policy_consent(boolean, text),
  public.accept_payment_policies(uuid, integer[], integer, integer, text),
  public.accept_policies(integer[], text)
to authenticated;

grant execute on function
  public.get_public_policies(),
  public.get_public_policy(text),
  public.get_business_profile(),
  public.get_payment_terms()
to anon, authenticated;
