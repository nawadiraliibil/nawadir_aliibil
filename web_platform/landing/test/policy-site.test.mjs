// ADMIN-POLICIES-20261216 — اختبارات صفحات السياسات العامة والعارض المشترك.
// التشغيل: node --test web_platform/landing/test/
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

import { policyProblems, renderPolicyHtml, toPlainText } from '../lib/policy-markdown.mjs';
import {
  ASSET_VERSION,
  CACHE_NONE,
  CACHE_OK,
  POLICY_PAGES,
  callRpc,
  excerpt,
  formatDate,
  handlePoliciesRequest,
  handlePolicyRequest,
} from '../lib/policy-site.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const landing = join(here, '..');
const repo = join(landing, '..', '..');
const readJson = (path) => JSON.parse(readFileSync(path, 'utf8'));
const fixture = (name) => readJson(join(repo, 'contracts', 'fixtures', name));

const BUSINESS = fixture('business-profile-public.json');
const POLICIES = fixture('public-policies.json');
const PLACEHOLDER_POLICY = fixture('public-policy.json');

const PUBLISHED = {
  kind: 'PAYMENT_REFUND',
  slug: 'refund-policy',
  name_ar: 'سياسة الدفع والاسترداد',
  document_id: 9,
  version: 2,
  title: 'سياسة الدفع والاسترداد',
  summary: 'رسوم نشر الإعلان وحالات الاسترداد.',
  content:
    '## الرسوم\n\nرسوم **نشر الإعلان** تدفع مقدمًا.\n\n### المدة\n\n- ثلاثون يومًا\n- تجديد يدوي\n\n## التواصل\n\nراجع [الشروط](/terms) أو [موقعنا](https://nawaderalibil.com).',
  content_format: 'MARKDOWN',
  body: 'الرسوم\n\nرسوم نشر الإعلان تدفع مقدمًا.',
  change_summary: 'توضيح مدة الإعلان.',
  effective_at: '2026-12-20T21:00:00+00:00',
  published_at: '2026-12-13T09:30:00+00:00',
  is_placeholder: false,
};

const PUBLISHED_LIST = [
  ...POLICIES,
  {
    kind: 'PAYMENT_REFUND',
    slug: 'refund-policy',
    title: PUBLISHED.title,
    name_ar: PUBLISHED.name_ar,
    summary: PUBLISHED.summary,
    version: 2,
    document_id: 9,
    effective_at: PUBLISHED.effective_at,
    published_at: PUBLISHED.published_at,
    is_placeholder: false,
  },
];

const CONFIG_URL = 'https://example.supabase.co';

/** fetch وهمي: يعيد لكل دالة ما في responses (قيمة، أو { status, body }، أو دالة ترمي). */
function fakeFetch(responses, calls = []) {
  return async (url, init) => {
    const name = String(url).split('/rpc/')[1];
    calls.push({ name, url: String(url), init });
    const entry = responses[name];
    if (typeof entry === 'function') return entry();
    if (entry && typeof entry === 'object' && 'status' in entry && 'body' in entry) {
      return new Response(JSON.stringify(entry.body), { status: entry.status });
    }
    if (entry === undefined) return new Response('{}', { status: 404 });
    return new Response(JSON.stringify(entry), { status: 200, headers: { 'Content-Type': 'application/json' } });
  };
}

const notFoundBody = { status: 400, body: { code: 'P0001', message: 'NOT_FOUND', details: '{"resource": "policy"}', hint: null } };

function config(responses, calls) {
  return { url: CONFIG_URL, key: 'sb_publishable_test', fetchImpl: fakeFetch(responses, calls) };
}

const get = (path) => new Request(`https://nawaderalibil.com${path}`);

// ---------------------------------------------------------------------------
// العارض: حالات المطابقة المشتركة مع الخادم والجوال
// ---------------------------------------------------------------------------

test('العارض يطابق كل حالات contracts/fixtures/policy-content.json', () => {
  const { cases } = fixture('policy-content.json');
  assert.ok(cases.length >= 10);
  for (const item of cases) {
    assert.deepEqual(policyProblems(item.content), item.problems, `${item.name}: problems`);
    assert.deepEqual(policyProblems(item.content, { publish: true }), item.publish_problems, `${item.name}: publish`);
    const rendered = renderPolicyHtml(item.content);
    if ('html' in item) assert.equal(rendered.html, item.html, `${item.name}: html`);
    if ('toc' in item) assert.deepEqual(rendered.toc, item.toc, `${item.name}: toc`);
    if ('plain' in item) assert.equal(toPlainText(item.content), item.plain, `${item.name}: plain`);
  }
});

// ---------------------------------------------------------------------------
// القراءة
// ---------------------------------------------------------------------------

test('callRpc: يرسل المفتاح العام وحده في apikey ويعيد الجسم', async () => {
  const calls = [];
  const result = await callRpc('get_public_policies', {}, config({ get_public_policies: POLICIES }, calls));
  assert.deepEqual(result, POLICIES);
  assert.equal(calls[0].url, `${CONFIG_URL}/rest/v1/rpc/get_public_policies`);
  assert.equal(calls[0].init.method, 'POST');
  assert.equal(calls[0].init.headers.apikey, 'sb_publishable_test');
  assert.equal(calls[0].init.headers.Authorization, undefined);
});

test('callRpc: رمز الخطأ من الخادم، وNOT_CONFIGURED وUPSTREAM_ERROR', async () => {
  await assert.rejects(callRpc('get_public_policy', { p_slug: 'x' }, config({ get_public_policy: notFoundBody })), {
    code: 'NOT_FOUND',
    status: 400,
  });
  await assert.rejects(callRpc('get_public_policies', {}, { url: '', key: '' }), { code: 'NOT_CONFIGURED' });
  const failing = {
    url: CONFIG_URL,
    key: 'k',
    fetchImpl: async () => {
      throw new TypeError('network');
    },
  };
  await assert.rejects(callRpc('get_public_policies', {}, failing), { code: 'UPSTREAM_ERROR' });
  await assert.rejects(
    callRpc('get_public_policies', {}, config({ get_public_policies: { status: 500, body: { message: 'boom <x>' } } })),
    { code: 'UPSTREAM_ERROR', status: 500 },
  );
});

// ---------------------------------------------------------------------------
// صفحة سياسة
// ---------------------------------------------------------------------------

test('سياسة منشورة: النص والفهرس والإصدار والتواريخ والبيانات المنظمة والتخزين', async () => {
  const calls = [];
  const response = await handlePolicyRequest(
    get('/api/policy?slug=refund-policy'),
    config({ get_public_policy: PUBLISHED, get_public_policies: PUBLISHED_LIST, get_business_profile: BUSINESS }, calls),
  );
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('Cache-Control'), CACHE_OK);
  assert.equal(response.headers.get('X-Robots-Tag'), 'index, follow');
  assert.match(response.headers.get('Content-Type'), /text\/html/);
  assert.match(response.headers.get('Content-Security-Policy'), /script-src 'self'/);
  const html = await response.text();
  assert.match(html, /<html lang="ar" dir="rtl">/);
  assert.match(html, /<link rel="canonical" href="https:\/\/nawaderalibil\.com\/refund-policy">/);
  assert.match(html, /<h1 id="doc-title">سياسة الدفع والاسترداد<\/h1>/);
  assert.match(html, /<dt>الإصدار<\/dt><dd>2<\/dd>/);
  assert.match(html, /<time datetime="2026-12-20T21:00:00.000Z">21 ديسمبر 2026<\/time>/);
  assert.match(html, /ما الجديد في هذا الإصدار:<\/strong> توضيح مدة الإعلان\./);
  assert.match(html, /<nav class="doc-toc"[\s\S]*<a href="#sec-1">الرسوم<\/a><ol><li><a href="#sec-1-1">المدة<\/a>/);
  assert.match(html, /<h3 id="sec-1-1">المدة<\/h3>/);
  assert.match(html, /<a href="\/terms">الشروط<\/a>/);
  assert.match(html, /<a href="https:\/\/nawaderalibil\.com" rel="noopener noreferrer" target="_blank">/);
  assert.match(html, /<a href="\/refund-policy" aria-current="page">/);
  assert.match(html, /<meta name="description" content="رسوم نشر الإعلان وحالات الاسترداد\.">/);
  assert.match(html, /"@type":"BreadcrumbList"/);
  assert.match(html, new RegExp(`/assets/policy\\.css\\?v=${ASSET_VERSION}`));
  assert.match(html, /data-doc-actions hidden/);
  assert.equal(calls.find((call) => call.name === 'get_public_policy').init.body, '{"p_slug":"refund-policy"}');
});

test('تهريب كل ما يأتي من قاعدة البيانات، ولا إغلاق لوسم script من البيانات المنظمة', async () => {
  const evil = {
    ...PUBLISHED,
    title: 'عنوان </script><script>alert(1)</script>',
    summary: '"><img src=x onerror=alert(1)>',
    change_summary: '<b>x</b>',
    content: '## قسم\n\nنص [رابط](javascript:alert(1)) و<script>.',
  };
  const response = await handlePolicyRequest(
    get('/api/policy?slug=refund-policy'),
    config({
      get_public_policy: evil,
      get_public_policies: PUBLISHED_LIST,
      get_business_profile: { ...BUSINESS, legal_name: '<i>منشأة</i>' },
    }),
  );
  const html = await response.text();
  assert.doesNotMatch(html, /<script>alert/);
  assert.doesNotMatch(html, /<img src=x/);
  assert.doesNotMatch(html, /<b>x<\/b>/);
  assert.doesNotMatch(html, /<i>منشأة<\/i>/);
  assert.doesNotMatch(html, /href="javascript:/);
  const ld = html.match(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/)[1];
  assert.doesNotMatch(ld, /<\//);
  assert.equal(JSON.parse(ld)['@graph'][0].name, evil.title);
});

test('نص مؤقت منشور: لا يعرض ولا يفهرس', async () => {
  const response = await handlePolicyRequest(
    get('/api/policy?slug=terms'),
    config({ get_public_policy: PLACEHOLDER_POLICY, get_public_policies: POLICIES, get_business_profile: BUSINESS }),
  );
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('X-Robots-Tag'), 'noindex, follow');
  const html = await response.text();
  assert.match(html, /<meta name="robots" content="noindex, follow">/);
  assert.match(html, /تُنشر النسخة المعتمدة من هذه الصفحة هنا قريبًا/);
  assert.match(html, /<h1 id="doc-title">الشروط والأحكام<\/h1>/);
  assert.doesNotMatch(html, /نص مؤقت لأغراض التطوير/);
  assert.doesNotMatch(html, /application\/ld\+json/);
});

test('سياسة غير منشورة (NOT_FOUND): صفحة «قيد الإعداد» 200 دون فهرسة', async () => {
  const response = await handlePolicyRequest(
    get('/api/policy?slug=advertising-policy'),
    config({ get_public_policy: notFoundBody, get_public_policies: POLICIES, get_business_profile: BUSINESS }),
  );
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('Cache-Control'), CACHE_OK);
  const html = await response.text();
  assert.match(html, /<h1 id="doc-title">سياسة نشر الإعلانات<\/h1>/);
  assert.match(html, /<meta name="robots" content="noindex, follow">/);
});

test('حذف الحساب: طريقة الطلب بالبريد ظاهرة ولو لم تنشر السياسة', async () => {
  const response = await handlePolicyRequest(
    get('/api/policy?slug=account-deletion'),
    config({ get_public_policy: notFoundBody, get_public_policies: POLICIES, get_business_profile: BUSINESS }),
  );
  const html = await response.text();
  assert.match(html, /<h2 id="deletion-title">طلب حذف الحساب<\/h2>/);
  const subject = encodeURIComponent('طلب حذف حساب');
  assert.ok(html.includes(`href="mailto:info@nawaderalibil.com?subject=${subject}"`));
  assert.match(html, /لا ترسل رمز التحقق أو بيانات بطاقتك/);
});

test('تعذر القراءة: 503 دون تخزين، ويبقى طلب الحذف بالبريد الاحتياطي', async () => {
  const response = await handlePolicyRequest(get('/api/policy?slug=account-deletion'), {
    url: CONFIG_URL,
    key: 'k',
    fetchImpl: async () => new Response('upstream down', { status: 502 }),
  });
  assert.equal(response.status, 503);
  assert.equal(response.headers.get('Cache-Control'), CACHE_NONE);
  assert.equal(response.headers.get('Retry-After'), '60');
  const html = await response.text();
  assert.match(html, /تعذر عرض الصفحة الآن/);
  assert.match(html, /mailto:info@nawaderalibil\.com\?subject=/);
});

test('دون متغيرات البيئة: 503', async () => {
  const response = await handlePolicyRequest(get('/api/policy?slug=privacy'), { url: undefined, key: undefined });
  assert.equal(response.status, 503);
});

test('نص قديم بصيغة PLAIN معتمد: فقرات وأسطر مهربة', async () => {
  const plain = {
    ...PLACEHOLDER_POLICY,
    is_placeholder: false,
    content: 'سطر أول\nسطر <ثان>\n\nفقرة ثانية',
    body: 'سطر أول\nسطر <ثان>\n\nفقرة ثانية',
  };
  const response = await handlePolicyRequest(
    get('/api/policy?slug=terms'),
    config({ get_public_policy: plain, get_public_policies: POLICIES, get_business_profile: BUSINESS }),
  );
  const html = await response.text();
  assert.match(html, /<p>سطر أول<br>سطر &lt;ثان&gt;<\/p>\n<p>فقرة ثانية<\/p>/);
  assert.doesNotMatch(html, /class="doc-toc"/);
});

test('صفحة التواصل والتذييل: الحقول المعبأة فقط، وروابط هاتف وواتساب آمنة', async () => {
  const business = {
    ...BUSINESS,
    phone: '+966 9200 00000',
    whatsapp: '+966500000000',
    working_hours: 'الأحد إلى الخميس',
    cr_number: '1010000000',
  };
  const response = await handlePolicyRequest(
    get('/api/policy?slug=contact'),
    config({ get_public_policy: notFoundBody, get_public_policies: POLICIES, get_business_profile: business }),
  );
  const html = await response.text();
  assert.match(html, /<h2 id="contact-title">قنوات التواصل<\/h2>/);
  assert.match(html, /href="tel:\+966920000000"/);
  assert.match(html, /href="https:\/\/wa\.me\/966500000000"/);
  assert.match(html, /<dt>رقم السجل التجاري<\/dt><dd>1010000000<\/dd>/);
  assert.match(html, /<dt>ساعات العمل<\/dt><dd>الأحد إلى الخميس<\/dd>/);
  assert.doesNotMatch(html, /الرقم الضريبي/);
  assert.doesNotMatch(html, /العنوان الوطني/);

  const bare = await handlePolicyRequest(
    get('/api/policy?slug=contact'),
    config({ get_public_policy: notFoundBody, get_public_policies: POLICIES, get_business_profile: BUSINESS }),
  );
  const bareHtml = await bare.text();
  assert.doesNotMatch(bareHtml, /tel:/);
  assert.doesNotMatch(bareHtml, /wa\.me/);
  assert.doesNotMatch(bareHtml, /class="doc-facts"/);
});

test('مسار غير معروف يحول إلى الفهرس، وطرق غير GET/HEAD مرفوضة، وHEAD بلا جسم', async () => {
  const cfg = config({ get_public_policy: PUBLISHED, get_public_policies: PUBLISHED_LIST, get_business_profile: BUSINESS });
  const unknown = await handlePolicyRequest(get('/api/policy?slug=../admin'), cfg);
  assert.equal(unknown.status, 302);
  assert.equal(unknown.headers.get('Location'), '/policies');
  const post = await handlePolicyRequest(new Request('https://nawaderalibil.com/terms', { method: 'POST', body: 'x' }), cfg);
  assert.equal(post.status, 405);
  assert.equal(post.headers.get('Allow'), 'GET, HEAD');
  const head = await handlePolicyRequest(
    new Request('https://nawaderalibil.com/api/policy?slug=refund-policy', { method: 'HEAD' }),
    cfg,
  );
  assert.equal(head.status, 200);
  assert.equal(await head.text(), '');
});

// ---------------------------------------------------------------------------
// فهرس السياسات
// ---------------------------------------------------------------------------

test('الفهرس: الست بحالاتها، والمعتمد بإصداره وتاريخ سريانه', async () => {
  const response = await handlePoliciesRequest(
    get('/api/policies'),
    config({ get_public_policies: PUBLISHED_LIST, get_business_profile: BUSINESS }),
  );
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('X-Robots-Tag'), 'index, follow');
  const html = await response.text();
  for (const page of POLICY_PAGES) assert.ok(html.includes(`href="/${page.slug}"`), page.slug);
  assert.match(html, /<a href="\/refund-policy">سياسة الدفع والاسترداد<\/a><\/h2><p>رسوم نشر الإعلان وحالات الاسترداد\.<\/p><p class="doc-item-meta">الإصدار 2/);
  assert.equal((html.match(/قيد الإعداد/g) ?? []).length, 5);
});

test('الفهرس دون سياسة معتمدة: لا يفهرس؛ وتعذر القراءة 503', async () => {
  const none = await handlePoliciesRequest(
    get('/api/policies'),
    config({ get_public_policies: POLICIES, get_business_profile: BUSINESS }),
  );
  assert.equal(none.headers.get('X-Robots-Tag'), 'noindex, follow');
  const down = await handlePoliciesRequest(get('/api/policies'), { url: CONFIG_URL, key: 'k', fetchImpl: async () => new Response('', { status: 503 }) });
  assert.equal(down.status, 503);
  assert.match(await down.text(), /تعذر التحميل/);
});

// ---------------------------------------------------------------------------
// مساعدات وإعدادات
// ---------------------------------------------------------------------------

test('formatDate بتوقيت الرياض، وexcerpt لا يقطع كلمة', () => {
  assert.equal(formatDate('2026-12-16T21:30:00Z'), '17 ديسمبر 2026');
  assert.equal(formatDate('not a date'), '');
  assert.equal(formatDate(null), '');
  const long = 'كلمة '.repeat(60);
  const cut = excerpt(long);
  assert.ok(cut.length <= 156);
  assert.ok(cut.endsWith('كلمة…'));
});

test('vercel.json يعيد كتابة كل مسار سياسة، وروابط التذييل والخريطة تغطيها', () => {
  const vercel = readJson(join(landing, 'vercel.json'));
  const rewrites = new Map(vercel.rewrites.map((rule) => [rule.source, rule.destination]));
  assert.equal(rewrites.get('/policies'), '/api/policies');
  for (const page of POLICY_PAGES) assert.equal(rewrites.get(`/${page.slug}`), `/api/policy?slug=${page.slug}`);

  const index = readFileSync(join(landing, 'index.html'), 'utf8');
  const sitemap = readFileSync(join(landing, 'sitemap.xml'), 'utf8');
  for (const path of ['/policies', ...POLICY_PAGES.map((page) => `/${page.slug}`)]) {
    assert.ok(index.includes(`href="${path}"`), `index.html → ${path}`);
    assert.ok(sitemap.includes(`<loc>https://nawaderalibil.com${path}</loc>`), `sitemap → ${path}`);
  }
});

test('نسخة site.css واحدة في الصفحات الثابتة والمولدة', () => {
  const version = (text) => text.match(/site\.css\?v=([\w]+)/)[1];
  const index = version(readFileSync(join(landing, 'index.html'), 'utf8'));
  const notFound = version(readFileSync(join(landing, '404.html'), 'utf8'));
  const generated = readFileSync(join(landing, 'lib', 'policy-site.mjs'), 'utf8').match(/SITE_CSS_VERSION = '(\w+)'/)[1];
  assert.equal(notFound, index);
  assert.equal(generated, index);
});
