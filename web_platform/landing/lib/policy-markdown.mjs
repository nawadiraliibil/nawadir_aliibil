// ADMIN-POLICIES-20261216 — عارض نصوص السياسات (Markdown مقيد) المشترك بين الصفحات العامة
// (دوال Vercel في landing/api) ومعاينة لوحة الإدارة. المواصفة: contracts/api/policy-content.md،
// وحالات المطابقة: contracts/fixtures/policy-content.json (يلتزم بها عارض الجوال أيضًا).
//
// القواعد: عناوين «## » و«### »، فقرات، قوائم «- » و«1. »، **عريض**، روابط [نص](هدف) بأهداف
// https:// أو mailto: أو tel: أو /مسار داخلي، وعلامات الاستكمال [[...]] في المسودات فقط.
// لا HTML إطلاقًا: كل نص يهرَّب، والرابط بهدف غير مسموح يبقى نصًا عاديًا.
// بلا اعتماديات، ويعمل في Node والمتصفح.

const SAFE_HREF = /^(https:\/\/[^\s<>"]+|mailto:[^\s<>"]+@[^\s<>"]+|tel:\+?[0-9]{3,15}|\/[a-z0-9/#?=&._-]*)$/;
const LINK_TARGETS = /\]\(([^)]*)\)/g;
const PLACEHOLDER = /\[\[[^\]]*\]\]/;
const CONTROL = /[\x01-\x08\x0B\x0C\x0E-\x1F\x7F]/;
const HTML_TAG = /<[A-Za-z/!?]/;

export const MAX_CONTENT_CHARS = 100000;
export const MIN_CONTENT_CHARS = 20;

/** هل الهدف مسموح رابطًا؟ */
export function isSafeHref(href) {
  return typeof href === 'string' && SAFE_HREF.test(href);
}

/** تهريب HTML لكل نص يخرج من العارض. */
export function escapeHtml(value) {
  return String(value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function normalize(content) {
  return String(content ?? '').replace(/\r\n?/g, '\n');
}

/**
 * مشكلات المحتوى، مطابقة لـ private.policy_content_problems في الخادم.
 * publish=true يضيف منع علامات الاستكمال.
 */
export function policyProblems(content, { publish = false } = {}) {
  const text = normalize(content);
  // btrim في PostgreSQL يزيل المسافات فقط.
  if ([...text.replace(/^ +| +$/g, '')].length < MIN_CONTENT_CHARS) return ['too_short'];
  const problems = [];
  if ([...text].length > MAX_CONTENT_CHARS) problems.push('too_long');
  if (CONTROL.test(text)) problems.push('control_chars');
  if (HTML_TAG.test(text)) problems.push('html_not_allowed');
  for (const match of text.matchAll(LINK_TARGETS)) {
    if (!SAFE_HREF.test(match[1] ?? '')) {
      problems.push('bad_link');
      break;
    }
  }
  if (publish && PLACEHOLDER.test(text)) problems.push('placeholders');
  return problems;
}

/** هل في النص علامات استكمال [[...]]؟ */
export function hasPlaceholders(content) {
  return PLACEHOLDER.test(normalize(content));
}

// ---------------------------------------------------------------------------
// السطر: نص، عريض، رابط، علامة استكمال
// ---------------------------------------------------------------------------

function pushText(out, value) {
  if (!value) return;
  const last = out[out.length - 1];
  if (last && last.type === 'text') last.value += value;
  else out.push({ type: 'text', value });
}

/** يحلل سطرًا إلى عقد: text | strong | link | placeholder. */
export function parseInline(source, { allowStrong = true } = {}) {
  const out = [];
  let i = 0;
  let buffer = '';
  const flush = () => {
    pushText(out, buffer);
    buffer = '';
  };
  while (i < source.length) {
    if (source.startsWith('[[', i)) {
      const end = source.indexOf(']]', i + 2);
      if (end !== -1 && !source.slice(i + 2, end).includes(']')) {
        flush();
        out.push({ type: 'placeholder', value: source.slice(i + 2, end) });
        i = end + 2;
        continue;
      }
    }
    if (allowStrong && source.startsWith('**', i)) {
      const end = source.indexOf('**', i + 2);
      if (end > i + 2) {
        flush();
        out.push({ type: 'strong', children: parseInline(source.slice(i + 2, end), { allowStrong: false }) });
        i = end + 2;
        continue;
      }
    }
    if (source[i] === '[') {
      const close = source.indexOf(']', i + 1);
      if (close > i + 1 && source[close + 1] === '(') {
        const end = source.indexOf(')', close + 2);
        const label = source.slice(i + 1, close);
        const href = end === -1 ? '' : source.slice(close + 2, end);
        if (end !== -1 && !label.includes('[') && isSafeHref(href)) {
          flush();
          out.push({ type: 'link', href, children: parseInline(label, { allowStrong }) });
          i = end + 1;
          continue;
        }
      }
    }
    buffer += source[i];
    i += 1;
  }
  flush();
  return out;
}

// ---------------------------------------------------------------------------
// الكتل: عناوين وفقرات وقوائم
// ---------------------------------------------------------------------------

/**
 * يحلل المحتوى إلى كتل:
 * heading {level 2|3, id, children} | paragraph {children} | list {ordered, start, items}.
 * معرفات العناوين: sec-1، sec-1-1 … بترتيب ظهورها (للفهرس والروابط المباشرة).
 */
export function parsePolicy(content) {
  const lines = normalize(content).split('\n');
  const blocks = [];
  let paragraph = [];
  let list = null;
  let h2 = 0;
  let h3 = 0;

  const flushParagraph = () => {
    if (paragraph.length) {
      blocks.push({ type: 'paragraph', children: parseInline(paragraph.join(' ')) });
      paragraph = [];
    }
  };
  const flushList = () => {
    if (list) {
      blocks.push({
        type: 'list',
        ordered: list.ordered,
        start: list.start,
        items: list.items.map((item) => parseInline(item)),
      });
      list = null;
    }
  };

  for (const raw of lines) {
    const line = raw.replace(/\s+$/, '');
    const trimmed = line.trim();
    if (!trimmed) {
      flushParagraph();
      flushList();
      continue;
    }
    const heading = /^(#{2,3})[ \t]+(.+)$/.exec(trimmed);
    if (heading) {
      flushParagraph();
      flushList();
      const level = heading[1].length;
      let id;
      if (level === 2) {
        h2 += 1;
        h3 = 0;
        id = `sec-${h2}`;
      } else {
        h3 += 1;
        id = `sec-${h2}-${h3}`;
      }
      blocks.push({ type: 'heading', level, id, children: parseInline(heading[2].trim()) });
      continue;
    }
    const bullet = /^[-*•][ \t]+(.+)$/.exec(trimmed);
    const numbered = /^(\d{1,3})[.)][ \t]+(.+)$/.exec(trimmed);
    if (bullet || numbered) {
      flushParagraph();
      const ordered = Boolean(numbered);
      if (!list || list.ordered !== ordered) {
        flushList();
        list = { ordered, start: ordered ? Number(numbered[1]) : 1, items: [] };
      }
      list.items.push(ordered ? numbered[2] : bullet[1]);
      continue;
    }
    // سطر مزاح بعد عنصر قائمة يكمله؛ غيره يبدأ فقرة.
    if (list && /^[ \t]/.test(raw) && list.items.length) {
      list.items[list.items.length - 1] += ` ${trimmed}`;
      continue;
    }
    flushList();
    paragraph.push(trimmed);
  }
  flushParagraph();
  flushList();
  return blocks;
}

/** نص العقد دون تنسيق (للفهرس والعناوين). */
export function inlineText(nodes) {
  return nodes
    .map((node) => {
      if (node.type === 'text') return node.value;
      if (node.type === 'placeholder') return `[[${node.value}]]`;
      return inlineText(node.children);
    })
    .join('');
}

/** الفهرس: عناوين المستوى الثاني والثالث. */
export function tableOfContents(blocks) {
  return blocks
    .filter((block) => block.type === 'heading')
    .map((block) => ({ id: block.id, level: block.level, text: inlineText(block.children) }));
}

// ---------------------------------------------------------------------------
// HTML
// ---------------------------------------------------------------------------

function renderInline(nodes, options) {
  return nodes
    .map((node) => {
      switch (node.type) {
        case 'text':
          return escapeHtml(node.value);
        case 'strong':
          return `<strong>${renderInline(node.children, options)}</strong>`;
        case 'placeholder':
          return `<mark class="ph" title="يستكمل قبل النشر">[[${escapeHtml(node.value)}]]</mark>`;
        case 'link': {
          const internal = node.href.startsWith('/');
          const href = internal && options.internalBase ? options.internalBase + node.href : node.href;
          const external = href.startsWith('https://') && !internal;
          const attrs = external ? ' rel="noopener noreferrer" target="_blank"' : '';
          return `<a href="${escapeHtml(href)}"${attrs}>${renderInline(node.children, options)}</a>`;
        }
        default:
          return '';
      }
    })
    .join('');
}

/**
 * يحول المحتوى إلى HTML آمن. options.internalBase: بادئة للروابط الداخلية (/terms) عند
 * العرض خارج الموقع، مثل معاينة اللوحة: https://nawaderalibil.com
 * يعيد { html, toc }.
 */
export function renderPolicyHtml(content, options = {}) {
  const blocks = parsePolicy(content);
  const html = blocks
    .map((block) => {
      if (block.type === 'heading') {
        const tag = `h${block.level}`;
        return `<${tag} id="${block.id}">${renderInline(block.children, options)}</${tag}>`;
      }
      if (block.type === 'paragraph') return `<p>${renderInline(block.children, options)}</p>`;
      const tag = block.ordered ? 'ol' : 'ul';
      const start = block.ordered && block.start !== 1 ? ` start="${block.start}"` : '';
      const items = block.items.map((item) => `<li>${renderInline(item, options)}</li>`).join('');
      return `<${tag}${start}>${items}</${tag}>`;
    })
    .join('\n');
  return { html, toc: tableOfContents(blocks) };
}

/**
 * النص العادي كما يولده الخادم في الحقل body (private.policy_plain_text): لمعاينة ما تعرضه
 * الإصدارات السابقة من التطبيق.
 */
export function toPlainText(content) {
  return normalize(content)
    .replace(/^#{2,3}[ \t]+/gm, '')
    .replace(/\*\*([^*]+)\*\*/g, '$1')
    .replace(/\[([^\]]+)\]\((mailto:|tel:)([^)]+)\)/g, '$1 ($3)')
    .replace(/\[([^\]]+)\]\(([^)]+)\)/g, '$1 ($2)')
    .replace(/^[ \t]*[-*][ \t]+/gm, '• ')
    .replace(/\n{3,}/g, '\n\n')
    .replace(/^[ \n\t]+|[ \n\t]+$/g, '');
}
