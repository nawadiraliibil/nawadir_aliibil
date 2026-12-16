// ADMIN-POLICIES-20261216 — يولد seed_policy_drafts.sql من drafts/*.md وdrafts/manifest.json.
// الاستخدام (من جذر المستودع): node supabase/scripts/policies/build_seed.mjs
// يتحقق من كل نص بعارض السياسات المشترك قبل التوليد، ويطبع md5 لكل محتوى للمطابقة بعد التنفيذ:
//   select kind, md5(content) from public.policy_drafts order by kind;
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { policyProblems } from '../../../web_platform/landing/lib/policy-markdown.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const manifest = JSON.parse(readFileSync(join(here, 'drafts', 'manifest.json'), 'utf8'));
const TAG = '$pol$';
// السياستان اللتان لهما إصدار مؤقت قائم: النشر يتطلب ملخص تعديلات، وإعادة الموافقة إلزامية.
const REPLACES_PLACEHOLDER = new Set(['TERMS', 'PRIVACY']);

const quote = (value) => {
  if (value.includes(TAG)) throw new Error(`النص يحتوي ${TAG}`);
  return `${TAG}${value}${TAG}`;
};

const parts = [
  '-- مولد بـ build_seed.mjs — لا تعدله يدويًا. ADMIN-POLICIES-20261216',
  '-- يضع مسودات السياسات الست الأولية للمراجعة (لا ينشر شيئًا). لا يكتب فوق مسودة قائمة.',
  'begin;',
];
const hashes = [];

for (const draft of manifest.drafts) {
  const content = readFileSync(join(here, 'drafts', `${draft.kind}.md`), 'utf8').replace(/\r\n?/g, '\n').trimEnd() + '\n';
  const problems = policyProblems(content);
  if (problems.length) throw new Error(`${draft.kind}: ${problems.join(', ')}`);
  const change = REPLACES_PLACEHOLDER.has(draft.kind) ? 'النص الأول المعتمد بدل النص المؤقت' : null;
  hashes.push(`${draft.kind} ${createHash('md5').update(content, 'utf8').digest('hex')}`);
  parts.push(`
insert into public.policy_drafts (kind, title, summary, content, change_summary, requires_reconsent, based_on_id)
select '${draft.kind}', ${quote(draft.title)}, ${quote(draft.summary)}, ${quote(content)},
  ${change ? quote(change) : 'null'}, ${REPLACES_PLACEHOLDER.has(draft.kind)},
  (select d.id from private.current_policy_documents() d where d.kind = '${draft.kind}')
where not exists (select 1 from public.policy_drafts dr where dr.kind = '${draft.kind}');
select private.audit(null, 'policy.draft_seeded', 'policy', '${draft.kind}',
  pg_catalog.jsonb_build_object('source', 'supabase/scripts/policies', 'content_length', ${[...content].length}))
where exists (select 1 from public.policy_drafts dr where dr.kind = '${draft.kind}' and dr.created_by is null
  and dr.lock_version = 1 and dr.created_at = now());`);
}

parts.push('\ncommit;', '', 'select kind, md5(content) as md5, lock_version from public.policy_drafts order by kind;', '');
writeFileSync(join(here, 'seed_policy_drafts.sql'), parts.join('\n'), 'utf8');
console.log(hashes.join('\n'));
