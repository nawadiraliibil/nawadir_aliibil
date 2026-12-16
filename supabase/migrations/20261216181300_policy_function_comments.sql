-- 36 policy_function_comments — ADMIN-POLICIES-20261216
-- أوصاف دوال إدارة السياسات (contracts/tools/build_rpc.mjs يشترط وصفًا لكل دالة عامة).
-- بيانات وصفية فقط: لا تغيير في السلوك ولا الصلاحيات.

comment on function public.admin_list_policies() is
  'قائمة السياسات الست بحالتها (مسودة، منشورة، مجدولة، مؤرشفة) وإصدارها الساري والمجدول والمسودة دون المحتوى.';
comment on function public.admin_get_policy(text) is
  'سياسة واحدة بمسودتها وإصدارها الساري والمجدول كاملة المحتوى.';
comment on function public.admin_list_policy_versions(text) is
  'إصدارات السياسة كلها، الأحدث أولًا، دون المحتوى.';
comment on function public.admin_get_policy_version(integer) is
  'إصدار منشور واحد بمحتواه.';
comment on function public.admin_save_policy_draft(text, text, text, text, text, boolean, integer) is
  'يحفظ مسودة السياسة بقفل تفاؤلي (p_expected_lock_version: NULL لمسودة جديدة). لا ينشر شيئًا.';
comment on function public.admin_discard_policy_draft(text, integer) is
  'يحذف مسودة السياسة؛ الإصدارات المنشورة لا تتأثر.';
comment on function public.admin_restore_policy_version(integer, integer) is
  'ينسخ نص إصدار سابق إلى المسودة لينشر إصدارًا جديدًا؛ لا يعدل الإصدار القديم.';
comment on function public.admin_publish_policy(text, integer, timestamp with time zone) is
  'يعتمد المسودة المحفوظة إصدارًا جديدًا ثابتًا: فوريًا أو مجدولًا (p_effective_at). يرفض علامات الاستكمال.';
comment on function public.admin_cancel_scheduled_policy(integer, text) is
  'يسحب إصدارًا مجدولًا قبل سريانه، ويعيد نصه إلى المسودة إن لم توجد مسودة.';
comment on function public.admin_set_policy_archived(text, boolean, text) is
  'يؤرشف سياسة غير إلزامية أو يعيدها؛ المؤرشفة لا تظهر في الصفحات العامة ولا التطبيق.';
comment on function public.admin_policy_consent_stats() is
  'إحصاءات الموافقات على الإصدارات السارية: موافقات الحساب والمستوفون وموافقات الدفع.';
comment on function public.admin_list_policy_consents(integer, uuid, text, integer, bigint) is
  'سجل الموافقات، الأحدث أولًا، بمؤشر id. لا يعرض أرقام الهواتف.';
comment on function public.admin_get_business_profile() is
  'بيانات المنشأة كاملة مع آخر تعديل.';
comment on function public.admin_update_business_profile(jsonb, timestamp with time zone) is
  'يحدث بيانات المنشأة (القيمة الفارغة تحذف الحقل) ويمنع الكتابة فوق تعديل متزامن.';
comment on function public.admin_set_payment_policy_consent(boolean, text) is
  'يفعل إلزام الموافقة على الشروط وسياسة الدفع والاسترداد قبل الدفع أو يوقفه.';
