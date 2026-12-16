// ADMIN-POLICIES-20261216 — صفحات السياسات العامة في nawaderalibil.com.
//
// تولدها دالتا Vercel (api/policy.mjs وapi/policies.mjs) عند الطلب من قاعدة البيانات المشتركة عبر
// الدوال العامة get_public_policy وget_public_policies وget_business_profile (العقد 1.10.0). يخزنها
// الـCDN دقيقة ثم يجددها في الخلفية، فيظهر الإصدار الجديد بعد نشره أو حلول موعده دون إعادة نشر
// الموقع. لا تقرأ إلا ما تعيده الدوال العامة: لا مسودات ولا بيانات إدارية.
//
// تحتاج متغيري البيئة SUPABASE_URL وSUPABASE_PUBLISHABLE_KEY (المفتاح العام فقط). بدونهما تعرض
// الصفحة «تعذر العرض» برمز 503.

import { escapeHtml, renderPolicyHtml } from './policy-markdown.mjs';

export const SITE_ORIGIN = 'https://nawaderalibil.com';
export const FALLBACK_EMAIL = 'info@nawaderalibil.com';
/** نسخة policy.css وpolicy.js؛ غيرها عند تعديل أحدهما (الأصول تخزن سنة). */
export const ASSET_VERSION = '20261216a';
const SITE_CSS_VERSION = '20261216a';

/** الصفحات الثابتة المسار. الاسم احتياطي عند تعذر القراءة؛ الأصل name_ar من قاعدة البيانات. */
export const POLICY_PAGES = Object.freeze([
  { slug: 'terms', kind: 'TERMS', name: 'الشروط والأحكام', short: 'الشروط والأحكام' },
  { slug: 'privacy', kind: 'PRIVACY', name: 'سياسة الخصوصية', short: 'الخصوصية' },
  { slug: 'refund-policy', kind: 'PAYMENT_REFUND', name: 'سياسة الدفع والاسترداد', short: 'الدفع والاسترداد' },
  { slug: 'advertising-policy', kind: 'ADVERTISING', name: 'سياسة نشر الإعلانات', short: 'نشر الإعلانات' },
  { slug: 'contact', kind: 'COMPLAINTS', name: 'سياسة الشكاوى والتواصل', short: 'الشكاوى والتواصل' },
  { slug: 'account-deletion', kind: 'ACCOUNT_DELETION', name: 'سياسة حذف الحساب والبيانات', short: 'حذف الحساب' },
]);

const INDEX_TITLE = 'السياسات والمستندات القانونية';

/** حقول المنشأة المعروضة في التذييل بترتيبها (التسميات كما في لوحة الإدارة). */
const BUSINESS_FOOTER_FIELDS = [
  ['legal_name', 'الاسم القانوني للمنشأة'],
  ['trade_name', 'الاسم التجاري'],
  ['cr_number', 'رقم السجل التجاري'],
  ['unified_number', 'الرقم الوطني الموحد'],
  ['vat_number', 'الرقم الضريبي'],
  ['national_address', 'العنوان الوطني'],
  ['working_hours', 'ساعات العمل'],
];

export const CACHE_OK = 'public, max-age=0, s-maxage=60, stale-while-revalidate=300';
export const CACHE_NONE = 'no-store';

// نفس ترويسات vercel.json؛ تكرر هنا كي تبقى على استجابة الدالة أيًّا كان ترتيب التطبيق.
const SECURITY_HEADERS = {
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Referrer-Policy': 'strict-origin-when-cross-origin',
  'Content-Security-Policy':
    "default-src 'self'; img-src 'self' data:; style-src 'self'; script-src 'self'; font-src 'self'; connect-src 'self'; manifest-src 'self'; object-src 'none'; base-uri 'self'; form-action 'none'; frame-ancestors 'none'; upgrade-insecure-requests",
};

// ---------------------------------------------------------------------------
// القراءة من قاعدة البيانات
// ---------------------------------------------------------------------------

export class RpcError extends Error {
  /** code: رمز الخطأ من الخادم (NOT_FOUND…) أو NOT_CONFIGURED أو UPSTREAM_ERROR. */
  constructor(code, status) {
    super(code);
    this.name = 'RpcError';
    this.code = code;
    this.status = status;
  }
}

/** يستدعي دالة عامة عبر REST. config: { url, key, fetchImpl?, timeoutMs? }. */
export async function callRpc(name, args, config) {
  const { url, key, fetchImpl = globalThis.fetch, timeoutMs = 6000 } = config ?? {};
  if (!url || !key) throw new RpcError('NOT_CONFIGURED', 0);
  let response;
  try {
    response = await fetchImpl(`${String(url).replace(/\/+$/, '')}/rest/v1/rpc/${name}`, {
      method: 'POST',
      headers: { apikey: key, 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify(args ?? {}),
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch {
    throw new RpcError('UPSTREAM_ERROR', 0);
  }
  let body = null;
  try {
    body = await response.json();
  } catch {
    body = null;
  }
  if (!response.ok) {
    const code = typeof body?.message === 'string' && /^[A-Z][A-Z0-9_]*$/.test(body.message) ? body.message : 'UPSTREAM_ERROR';
    throw new RpcError(code, response.status);
  }
  return body;
}

export function configFromEnv(env = globalThis.process?.env ?? {}) {
  return { url: env.SUPABASE_URL, key: env.SUPABASE_PUBLISHABLE_KEY };
}

async function settle(promise) {
  try {
    return { ok: true, value: await promise };
  } catch (error) {
    return { ok: false, error };
  }
}

function asList(value) {
  return Array.isArray(value) ? value.filter((item) => item && typeof item.slug === 'string') : [];
}

function asObject(value) {
  return value && typeof value === 'object' && !Array.isArray(value) ? value : {};
}

/**
 * بيانات صفحة سياسة. state:
 * - published: نص منشور معتمد (is_placeholder = false).
 * - pending: لم تنشر بعد، أو المنشور نص مؤقت للتطوير؛ لا يعرض النص ولا تفهرس الصفحة.
 * - unavailable: تعذرت القراءة (إعداد ناقص أو خطأ في الخادم).
 */
export async function loadPolicyPage(slug, config) {
  const [policy, policies, business] = await Promise.all([
    settle(callRpc('get_public_policy', { p_slug: slug }, config)),
    settle(callRpc('get_public_policies', {}, config)),
    settle(callRpc('get_business_profile', {}, config)),
  ]);
  const base = {
    policies: policies.ok ? asList(policies.value) : [],
    business: business.ok ? asObject(business.value) : {},
  };
  if (policy.ok) {
    const doc = asObject(policy.value);
    return { ...base, state: doc.is_placeholder === false ? 'published' : 'pending', policy: doc };
  }
  if (policy.error instanceof RpcError && policy.error.code === 'NOT_FOUND') {
    return { ...base, state: 'pending', policy: null };
  }
  return { ...base, state: 'unavailable', policy: null };
}

export async function loadPoliciesIndex(config) {
  const [policies, business] = await Promise.all([
    settle(callRpc('get_public_policies', {}, config)),
    settle(callRpc('get_business_profile', {}, config)),
  ]);
  return {
    state: policies.ok ? 'ok' : 'unavailable',
    policies: policies.ok ? asList(policies.value) : [],
    business: business.ok ? asObject(business.value) : {},
  };
}

// ---------------------------------------------------------------------------
// تنسيق
// ---------------------------------------------------------------------------

const DATE_FORMAT = new Intl.DateTimeFormat('ar-SA-u-ca-gregory-nu-latn', {
  timeZone: 'Asia/Riyadh',
  day: 'numeric',
  month: 'long',
  year: 'numeric',
});

/** تاريخ ميلادي بتوقيت الرياض، أو '' لقيمة غير صالحة. */
export function formatDate(iso) {
  const date = new Date(iso ?? '');
  return Number.isNaN(date.getTime()) ? '' : DATE_FORMAT.format(date);
}

function timeTag(iso) {
  const text = formatDate(iso);
  return text ? `<time datetime="${escapeHtml(new Date(iso).toISOString())}">${escapeHtml(text)}</time>` : '';
}

/** مقتطف للوصف: أول ~155 حرفًا دون قطع كلمة. */
export function excerpt(text, max = 155) {
  const flat = String(text ?? '')
    .replace(/\s+/g, ' ')
    .trim();
  if (flat.length <= max) return flat;
  const cut = flat.slice(0, max);
  const space = cut.lastIndexOf(' ');
  return `${(space > max * 0.6 ? cut.slice(0, space) : cut).trim()}…`;
}

function jsonLd(data) {
  // يمنع إغلاق وسم script من داخل النص.
  return JSON.stringify(data).replace(/</g, '\\u003c');
}

function pageInfo(slug, policies) {
  const page = POLICY_PAGES.find((item) => item.slug === slug);
  const live = policies.find((item) => item.slug === slug);
  return { page, name: live?.name_ar || page?.name || '' };
}

function emailOf(business) {
  return typeof business.email === 'string' && business.email ? business.email : FALLBACK_EMAIL;
}

function telHref(value) {
  const digits = String(value).replace(/[^\d+]/g, '');
  return /^\+?\d{3,15}$/.test(digits) ? `tel:${digits}` : null;
}

function whatsappHref(value) {
  const digits = String(value).replace(/\D/g, '');
  return /^\d{8,15}$/.test(digits) ? `https://wa.me/${digits}` : null;
}

// ---------------------------------------------------------------------------
// أجزاء الصفحة
// ---------------------------------------------------------------------------

const MAIL_ICON =
  '<svg aria-hidden="true" viewBox="0 0 24 24"><rect x="3.5" y="5.5" width="17" height="13" rx="2.6"/><path d="m4.8 7.6 7.2 5.3 7.2-5.3"/></svg>';

function head({ title, description, canonical, robots, ogType, structured }) {
  const fullTitle = `${title} | نوادر الإبل`;
  return `<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <title>${escapeHtml(fullTitle)}</title>
  <meta name="description" content="${escapeHtml(description)}">
  <link rel="canonical" href="${escapeHtml(canonical)}">
  <meta name="robots" content="${robots}">
  <meta name="theme-color" content="#111b1c">
  <meta name="color-scheme" content="light">
  <meta name="format-detection" content="telephone=no">
  <meta property="og:type" content="${ogType}">
  <meta property="og:site_name" content="نوادر الإبل">
  <meta property="og:locale" content="ar_SA">
  <meta property="og:url" content="${escapeHtml(canonical)}">
  <meta property="og:title" content="${escapeHtml(fullTitle)}">
  <meta property="og:description" content="${escapeHtml(description)}">
  <meta property="og:image" content="${SITE_ORIGIN}/og-image.jpg">
  <meta name="twitter:card" content="summary">
  <link rel="icon" href="/favicon.ico" sizes="48x48">
  <link rel="icon" href="/favicon.svg" type="image/svg+xml">
  <link rel="apple-touch-icon" href="/apple-touch-icon.png">
  <link rel="manifest" href="/site.webmanifest">
  <link rel="preload" href="/assets/fonts/readex-pro-arabic-wght.woff2" as="font" type="font/woff2" crossorigin>
  <link rel="preload" href="/assets/fonts/tajawal-arabic-400.woff2" as="font" type="font/woff2" crossorigin>
  <link rel="stylesheet" href="/assets/site.css?v=${SITE_CSS_VERSION}">
  <link rel="stylesheet" href="/assets/policy.css?v=${ASSET_VERSION}">
  <script src="/assets/policy.js?v=${ASSET_VERSION}" defer></script>${
    structured ? `\n  <script type="application/ld+json">${jsonLd(structured)}</script>` : ''
  }
</head>`;
}

function topBar() {
  return `<a class="skip" href="#main">تخطَّ إلى المحتوى</a>
  <header class="doc-top">
    <div class="wrap doc-top-inner">
      <a class="brand" href="/" aria-label="نوادر الإبل — الصفحة الرئيسية">
        <img src="/assets/emblem.svg" alt="" width="40" height="38">
        <span>نوادر الإبل</span>
      </a>
      <a class="doc-top-link" href="/policies">السياسات والمستندات</a>
    </div>
  </header>`;
}

function crumbs(current) {
  const items = [`<li><a href="/">الرئيسية</a></li>`];
  if (current) items.push(`<li><a href="/policies">السياسات والمستندات</a></li>`);
  items.push(`<li><span aria-current="page">${escapeHtml(current || 'السياسات والمستندات')}</span></li>`);
  return `<nav class="crumbs" aria-label="مسار التنقل"><ol>${items.join('')}</ol></nav>`;
}

function footer(business) {
  const email = emailOf(business);
  const platform = business.platform_name || 'نوادر الإبل';
  const links = [`<a href="/policies">السياسات</a>`]
    .concat(POLICY_PAGES.map((page) => `<a href="/${page.slug}">${escapeHtml(page.short)}</a>`))
    .join('\n        ');
  const facts = BUSINESS_FOOTER_FIELDS.filter(([key]) => typeof business[key] === 'string' && business[key])
    .map(([key, label]) => `<div><dt>${label}</dt><dd>${escapeHtml(business[key])}</dd></div>`);
  const phone = business.phone ? telHref(business.phone) : null;
  if (phone) {
    facts.push(
      `<div><dt>رقم خدمة العملاء</dt><dd><a href="${escapeHtml(phone)}" dir="ltr">${escapeHtml(business.phone)}</a></dd></div>`,
    );
  }
  const year = new Intl.DateTimeFormat('en', { timeZone: 'Asia/Riyadh', year: 'numeric' }).format(new Date());
  return `<footer class="footer doc-footer">
    <div class="wrap footer-inner">
      <a class="brand" href="/" aria-label="نوادر الإبل — الصفحة الرئيسية">
        <img src="/assets/emblem.svg" alt="" width="36" height="34" loading="lazy">
        <span>نوادر الإبل</span>
      </a>
      <nav class="footer-nav" aria-label="السياسات والمستندات">
        ${links}
      </nav>
      <a class="footer-mail" href="mailto:${escapeHtml(email)}">${MAIL_ICON}<span dir="ltr">${escapeHtml(email)}</span></a>${
        facts.length ? `\n      <dl class="doc-facts">${facts.join('')}</dl>` : ''
      }
      <p class="copy">© ${year} ${escapeHtml(platform)}. جميع الحقوق محفوظة.</p>
    </div>
  </footer>`;
}

function documentShell({ headHtml, main, business }) {
  return `<!doctype html>
<html lang="ar" dir="rtl">
${headHtml}
<body class="doc-page">
  ${topBar()}
  <main id="main" class="doc-main" tabindex="-1">
    <div class="wrap doc-wrap">
${main}
    </div>
  </main>
  ${footer(business)}
</body>
</html>
`;
}

/** صندوق قنوات التواصل (صفحة الشكاوى والتواصل): الحقول المعبأة فقط. */
function contactCard(business) {
  const email = emailOf(business);
  const rows = [
    `<li><span class="doc-card-key">البريد الإلكتروني</span> <a href="mailto:${escapeHtml(email)}" dir="ltr">${escapeHtml(email)}</a></li>`,
  ];
  const phone = business.phone ? telHref(business.phone) : null;
  if (phone) {
    rows.push(
      `<li><span class="doc-card-key">رقم خدمة العملاء</span> <a href="${escapeHtml(phone)}" dir="ltr">${escapeHtml(business.phone)}</a></li>`,
    );
  }
  const whatsapp = business.whatsapp ? whatsappHref(business.whatsapp) : null;
  if (whatsapp) {
    rows.push(
      `<li><span class="doc-card-key">واتساب</span> <a href="${escapeHtml(whatsapp)}" rel="noopener noreferrer" target="_blank" dir="ltr">${escapeHtml(business.whatsapp)}</a></li>`,
    );
  }
  if (business.working_hours) {
    rows.push(`<li><span class="doc-card-key">ساعات العمل</span> ${escapeHtml(business.working_hours)}</li>`);
  }
  return `<section class="doc-card" aria-labelledby="contact-title">
          <h2 id="contact-title">قنوات التواصل</h2>
          <ul class="doc-card-list">${rows.join('')}</ul>
        </section>`;
}

/**
 * صندوق طلب حذف الحساب: الطريقة المتاحة حاليًا طلب بالبريد (قرار المالك 2026-12-16، TEAM-DEC-023)،
 * بصياغة مسودة سياسة الحذف نفسها. يبقى ظاهرًا ولو لم تنشر السياسة بعد، لأن المتجرين يطلبان رابطًا عاملًا.
 */
function deletionCard(business) {
  const email = emailOf(business);
  const mailto = `mailto:${email}?subject=${encodeURIComponent('طلب حذف حساب')}`;
  return `<section class="doc-card doc-card-accent" aria-labelledby="deletion-title">
          <h2 id="deletion-title">طلب حذف الحساب</h2>
          <p>أرسل رسالة إلى <a href="mailto:${escapeHtml(email)}" dir="ltr">${escapeHtml(email)}</a> بعنوان «طلب حذف حساب»، واذكر فيها رقم الجوال المسجل في حسابك واسمك الظاهر في المنصة.</p>
          <p class="doc-card-note">لا ترسل رمز التحقق أو بيانات بطاقتك في رسالة الطلب.</p>
          <a class="doc-btn doc-btn-gold" href="${escapeHtml(mailto)}">أرسل طلب الحذف</a>
        </section>`;
}

function extraCard(slug, business) {
  if (slug === 'contact') return contactCard(business);
  if (slug === 'account-deletion') return deletionCard(business);
  return '';
}

function sideNav(currentSlug, policies) {
  const items = POLICY_PAGES.map((page) => {
    const live = policies.find((item) => item.slug === page.slug);
    const name = escapeHtml(live?.name_ar || page.name);
    return page.slug === currentSlug
      ? `<li><a href="/${page.slug}" aria-current="page">${name}</a></li>`
      : `<li><a href="/${page.slug}">${name}</a></li>`;
  });
  return `<aside class="doc-side">
          <nav aria-labelledby="side-title">
            <h2 id="side-title">السياسات والمستندات</h2>
            <ul>${items.join('')}</ul>
          </nav>
        </aside>`;
}

function tocNav(toc) {
  if (toc.length < 2) return '';
  const groups = [];
  for (const entry of toc) {
    if (entry.level === 2 || !groups.length) groups.push({ entry, children: [] });
    else groups[groups.length - 1].children.push(entry);
  }
  const link = (entry) => `<a href="#${entry.id}">${escapeHtml(entry.text)}</a>`;
  const items = groups
    .map(({ entry, children }) => {
      const sub = children.length ? `<ol>${children.map((child) => `<li>${link(child)}</li>`).join('')}</ol>` : '';
      return `<li>${link(entry)}${sub}</li>`;
    })
    .join('');
  return `<nav class="doc-toc" aria-labelledby="toc-title">
          <h2 id="toc-title">المحتويات</h2>
          <ol>${items}</ol>
        </nav>`;
}

function plainHtml(text) {
  return String(text ?? '')
    .replace(/\r\n?/g, '\n')
    .split(/\n{2,}/)
    .map((block) => block.trim())
    .filter(Boolean)
    .map((block) => `<p>${block.split('\n').map(escapeHtml).join('<br>')}</p>`)
    .join('\n');
}

function actions() {
  // تظهر بعد تحميل policy.js فقط؛ الطباعة متاحة دائمًا من المتصفح.
  return `<div class="doc-actions" data-doc-actions hidden>
            <button type="button" class="doc-btn" data-copy-link>نسخ الرابط</button>
            <button type="button" class="doc-btn" data-print>طباعة</button>
            <span class="doc-status" role="status" aria-live="polite"></span>
          </div>`;
}

// ---------------------------------------------------------------------------
// الصفحات
// ---------------------------------------------------------------------------

/** يعيد { status, html, cache, robots } لصفحة سياسة بحسب حالتها. */
export function renderPolicyPage(slug, data) {
  const { page, name } = pageInfo(slug, data.policies);
  const canonical = `${SITE_ORIGIN}/${slug}`;
  const business = data.business ?? {};

  if (data.state === 'published') {
    const doc = data.policy;
    const markdown = doc.content_format === 'MARKDOWN';
    const rendered = markdown ? renderPolicyHtml(doc.content ?? '') : { html: plainHtml(doc.content ?? doc.body), toc: [] };
    const title = doc.title || name;
    const description = excerpt(doc.summary || doc.body || '');
    const structured = {
      '@context': 'https://schema.org',
      '@graph': [
        {
          '@type': 'WebPage',
          '@id': `${canonical}#page`,
          url: canonical,
          name: title,
          description,
          inLanguage: 'ar',
          version: String(doc.version),
          datePublished: doc.published_at,
          dateModified: doc.published_at,
          publisher: { '@id': `${SITE_ORIGIN}/#org` },
        },
        {
          '@type': 'BreadcrumbList',
          itemListElement: [
            { '@type': 'ListItem', position: 1, name: 'الرئيسية', item: `${SITE_ORIGIN}/` },
            { '@type': 'ListItem', position: 2, name: 'السياسات والمستندات', item: `${SITE_ORIGIN}/policies` },
            { '@type': 'ListItem', position: 3, name: title, item: canonical },
          ],
        },
      ],
    };
    const eyebrow = name && name !== title ? `<p class="doc-eyebrow">${escapeHtml(name)}</p>` : '';
    const summary = doc.summary ? `<p class="doc-lead">${escapeHtml(doc.summary)}</p>` : '';
    const change = doc.change_summary
      ? `<p class="doc-change"><strong>ما الجديد في هذا الإصدار:</strong> ${escapeHtml(doc.change_summary)}</p>`
      : '';
    const main = `      ${crumbs(name || title)}
      <div class="doc-grid">
        <article class="doc" aria-labelledby="doc-title">
          <header class="doc-head">
            ${eyebrow}
            <h1 id="doc-title">${escapeHtml(title)}</h1>
            ${summary}
            <dl class="doc-meta">
              <div><dt>الإصدار</dt><dd>${escapeHtml(doc.version)}</dd></div>
              <div><dt>تاريخ السريان</dt><dd>${timeTag(doc.effective_at)}</dd></div>
              <div><dt>تاريخ النشر</dt><dd>${timeTag(doc.published_at)}</dd></div>
            </dl>
            ${change}
            ${actions()}
          </header>
          ${extraCard(slug, business)}
          ${tocNav(rendered.toc)}
          <div class="doc-body">
${rendered.html}
          </div>
        </article>
        ${sideNav(slug, data.policies)}
      </div>`;
    return {
      status: 200,
      cache: CACHE_OK,
      robots: 'index, follow',
      html: documentShell({
        headHtml: head({ title, description, canonical, robots: 'index, follow', ogType: 'article', structured }),
        main,
        business,
      }),
    };
  }

  const unavailable = data.state === 'unavailable';
  const heading = unavailable ? 'تعذر عرض الصفحة الآن' : name || page?.name || 'السياسات والمستندات';
  const email = emailOf(business);
  const message = unavailable
    ? `<p class="doc-lead">حدث خلل مؤقت في عرض ${escapeHtml(name || 'هذه الصفحة')}. حاول مرة أخرى بعد قليل.</p>`
    : `<p class="doc-lead">تُنشر النسخة المعتمدة من هذه الصفحة هنا قريبًا.</p>`;
  const main = `      ${crumbs(name || heading)}
      <div class="doc-grid">
        <article class="doc doc-pending" aria-labelledby="doc-title">
          <header class="doc-head">
            <h1 id="doc-title">${escapeHtml(heading)}</h1>
            ${message}
          </header>
          ${extraCard(slug, business)}
          <p>للاستفسار راسلنا على <a href="mailto:${escapeHtml(email)}" dir="ltr">${escapeHtml(email)}</a>.</p>
        </article>
        ${sideNav(slug, data.policies)}
      </div>`;
  return {
    status: unavailable ? 503 : 200,
    cache: unavailable ? CACHE_NONE : CACHE_OK,
    robots: 'noindex, follow',
    html: documentShell({
      headHtml: head({
        title: heading,
        description: `${name || heading} — نوادر الإبل`,
        canonical,
        robots: 'noindex, follow',
        ogType: 'website',
      }),
      main,
      business,
    }),
  };
}

/** صفحة /policies: كل السياسات بحالتها، والمعتمد منها برابطه وإصداره. */
export function renderPoliciesIndex(data) {
  const canonical = `${SITE_ORIGIN}/policies`;
  const business = data.business ?? {};
  const unavailable = data.state === 'unavailable';
  const cards = POLICY_PAGES.map((page) => {
    const live = data.policies.find((item) => item.slug === page.slug);
    const published = live && live.is_placeholder === false;
    const name = escapeHtml(live?.name_ar || page.name);
    const meta = published
      ? `<p class="doc-item-meta">الإصدار ${escapeHtml(live.version)} · ساري منذ ${timeTag(live.effective_at)}</p>`
      : `<p class="doc-item-meta"><span class="doc-badge">${unavailable ? 'تعذر التحميل' : 'قيد الإعداد'}</span></p>`;
    const summary = published && live.summary ? `<p>${escapeHtml(live.summary)}</p>` : '';
    return `<li class="doc-item"><h2><a href="/${page.slug}">${name}</a></h2>${summary}${meta}</li>`;
  });
  const anyPublished = data.policies.some((item) => item.is_placeholder === false);
  const robots = anyPublished ? 'index, follow' : 'noindex, follow';
  const description = 'الشروط والأحكام وسياسات الخصوصية والدفع والاسترداد ونشر الإعلانات والشكاوى وحذف الحساب في منصة نوادر الإبل.';
  const main = `      ${crumbs('')}
      <section class="doc doc-index" aria-labelledby="doc-title">
        <header class="doc-head">
          <h1 id="doc-title">${INDEX_TITLE}</h1>
          <p class="doc-lead">الشروط والسياسات التي تنظم استخدامك لمنصة نوادر الإبل وخدماتها. يظهر لكل مستند إصداره وتاريخ سريانه.</p>
        </header>
        <ul class="doc-items">${cards.join('')}</ul>
      </section>`;
  return {
    status: unavailable ? 503 : 200,
    cache: unavailable ? CACHE_NONE : CACHE_OK,
    robots,
    html: documentShell({
      headHtml: head({ title: INDEX_TITLE, description, canonical, robots, ogType: 'website' }),
      main,
      business,
    }),
  };
}

// ---------------------------------------------------------------------------
// معالجة الطلبات
// ---------------------------------------------------------------------------

function respond(request, page) {
  const headers = new Headers({
    'Content-Type': 'text/html; charset=utf-8',
    'Cache-Control': page.cache,
    'X-Robots-Tag': page.robots,
    ...SECURITY_HEADERS,
  });
  if (page.status === 503) headers.set('Retry-After', '60');
  return new Response(request.method === 'HEAD' ? null : page.html, { status: page.status, headers });
}

function methodNotAllowed() {
  return new Response('Method Not Allowed', {
    status: 405,
    headers: { Allow: 'GET, HEAD', 'Cache-Control': CACHE_NONE, 'Content-Type': 'text/plain; charset=utf-8' },
  });
}

function notFound() {
  // مسار سياسة غير معروف (طلب مباشر للدالة): يحول إلى فهرس السياسات.
  return new Response(null, { status: 302, headers: { Location: '/policies', 'Cache-Control': CACHE_NONE } });
}

/** api/policy.mjs: يستقبل ?slug= من إعادة الكتابة في vercel.json. */
export async function handlePolicyRequest(request, config = configFromEnv()) {
  if (request.method !== 'GET' && request.method !== 'HEAD') return methodNotAllowed();
  const slug = new URL(request.url).searchParams.get('slug') ?? '';
  if (!POLICY_PAGES.some((page) => page.slug === slug)) return notFound();
  const data = await loadPolicyPage(slug, config);
  return respond(request, renderPolicyPage(slug, data));
}

/** api/policies.mjs */
export async function handlePoliciesRequest(request, config = configFromEnv()) {
  if (request.method !== 'GET' && request.method !== 'HEAD') return methodNotAllowed();
  const data = await loadPoliciesIndex(config);
  return respond(request, renderPoliciesIndex(data));
}
