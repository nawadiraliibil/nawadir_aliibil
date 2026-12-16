-- 34 policy_kinds — ADMIN-POLICIES-20261216
-- أنواع السياسات الأربعة الجديدة. ترحيل مستقل لأن PostgreSQL لا يسمح باستخدام قيمة enum
-- جديدة في المعاملة التي أضافتها؛ يستخدمها الترحيل التالي (policy_management).
-- إضافي: لا يغير شيئًا في الإصدارات الحالية (get_current_policies وpending_policies يبقيان
-- على TERMS وPRIVACY وحدهما).

alter type public.policy_kind add value if not exists 'PAYMENT_REFUND';
alter type public.policy_kind add value if not exists 'ADVERTISING';
alter type public.policy_kind add value if not exists 'COMPLAINTS';
alter type public.policy_kind add value if not exists 'ACCOUNT_DELETION';
