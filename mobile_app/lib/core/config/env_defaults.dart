/// قيم افتراضية للتطوير تُستخدم عند عدم تمرير `--dart-define-from-file`.
///
/// ضع هنا عنوان مشروع Supabase والمفتاح العام (publishable/anon) فقط.
/// ممنوع وضع مفتاح `service_role` أو `sb_secret_...`؛ يرفضهما `Env.problem`.
/// القيم الممررة وقت البناء تتقدم دائمًا على هذه القيم.
const kDefaultSupabaseUrl = 'https://hscjnamllndyaxgovmtz.supabase.co';
const kDefaultSupabasePublishableKey =
    'sb_publishable_EPZdpzIIr-n-C45TWs686w_JhPVirKj';
