// أنواع عارض نصوص السياسات (policy-markdown.mjs). المواصفة: contracts/api/policy-content.md

export type ContentProblem =
  | 'too_short'
  | 'too_long'
  | 'control_chars'
  | 'html_not_allowed'
  | 'bad_link'
  | 'placeholders';

export type InlineNode =
  | { type: 'text'; value: string }
  | { type: 'strong'; children: InlineNode[] }
  | { type: 'link'; href: string; children: InlineNode[] }
  | { type: 'placeholder'; value: string };

export type PolicyBlock =
  | { type: 'heading'; level: 2 | 3; id: string; children: InlineNode[] }
  | { type: 'paragraph'; children: InlineNode[] }
  | { type: 'list'; ordered: boolean; start: number; items: InlineNode[][] };

export interface TocEntry {
  id: string;
  level: 2 | 3;
  text: string;
}

export const MAX_CONTENT_CHARS: number;
export const MIN_CONTENT_CHARS: number;

export function isSafeHref(href: unknown): boolean;
export function escapeHtml(value: unknown): string;
export function policyProblems(content: string, options?: { publish?: boolean }): ContentProblem[];
export function hasPlaceholders(content: string): boolean;
export function parseInline(source: string, options?: { allowStrong?: boolean }): InlineNode[];
export function parsePolicy(content: string): PolicyBlock[];
export function inlineText(nodes: InlineNode[]): string;
export function tableOfContents(blocks: PolicyBlock[]): TocEntry[];
export function renderPolicyHtml(
  content: string,
  options?: { internalBase?: string },
): { html: string; toc: TocEntry[] };
export function toPlainText(content: string): string;
