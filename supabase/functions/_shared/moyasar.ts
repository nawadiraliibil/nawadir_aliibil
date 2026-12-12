// عميل ميسر (Moyasar) الأدنى — MOBILE-PAY-20261207.
// يستخدم فواتير ميسر المستضافة (Invoices API): ننشئ فاتورة بالمبلغ ونفتح للمستخدم رابط
// صفحة الدفع الرسمية، فلا تمر بيانات البطاقة بالتطبيق ولا بالخادم. التأكيد دائمًا بإعادة
// جلب الفاتورة من واجهة ميسر بالمفتاح السري، لا بتصديق ما يصل في الطلب.
// الملف بلا اعتماديات ليعمل في Deno وNode (كما send-sms).

export const MOYASAR_BASE_URL = "https://api.moyasar.com/v1";

export interface MoyasarConfig {
  /** المفتاح السري `sk_…` من لوحة ميسر. لا يغادر الخادم. */
  secretKey: string;
  fetch: typeof fetch;
  baseUrl?: string;
}

export interface MoyasarPayment {
  id: string;
  status: string;
  /** بأصغر وحدة (هللة). */
  amount: number;
  currency: string;
  invoice_id?: string | null;
}

export interface MoyasarInvoice {
  id: string;
  status: string;
  amount: number;
  currency: string;
  url?: string;
  payments?: MoyasarPayment[];
}

export class MoyasarError extends Error {
  constructor(readonly status: number, message: string) {
    super(message);
    this.name = "MoyasarError";
  }
}

function headers(cfg: MoyasarConfig): Record<string, string> {
  return {
    Authorization: `Basic ${btoa(`${cfg.secretKey}:`)}`,
    "Content-Type": "application/json",
  };
}

async function call<T>(
  cfg: MoyasarConfig,
  method: "GET" | "POST",
  path: string,
  body?: unknown,
): Promise<T> {
  let res: Response;
  try {
    res = await cfg.fetch(`${cfg.baseUrl ?? MOYASAR_BASE_URL}${path}`, {
      method,
      headers: headers(cfg),
      body: body === undefined ? undefined : JSON.stringify(body),
    });
  } catch (e) {
    throw new MoyasarError(0, `network: ${(e as Error).message}`);
  }
  if (!res.ok) {
    // نص الخطأ من ميسر يحمل نوعه ورسالته؛ لا يحوي أسرارنا.
    const text = (await res.text().catch(() => "")).slice(0, 300);
    throw new MoyasarError(res.status, text || `http ${res.status}`);
  }
  return await res.json() as T;
}

export interface InvoiceInput {
  /** بالهللات. */
  amount: number;
  currency: "SAR";
  description: string;
  callbackUrl: string;
  successUrl: string;
  backUrl: string;
  expiredAt: string;
  metadata: Record<string, string>;
}

export function createInvoice(cfg: MoyasarConfig, input: InvoiceInput): Promise<MoyasarInvoice> {
  return call<MoyasarInvoice>(cfg, "POST", "/invoices", {
    amount: input.amount,
    currency: input.currency,
    description: input.description,
    callback_url: input.callbackUrl,
    success_url: input.successUrl,
    back_url: input.backUrl,
    expired_at: input.expiredAt,
    metadata: input.metadata,
  });
}

export function getInvoice(cfg: MoyasarConfig, id: string): Promise<MoyasarInvoice> {
  return call<MoyasarInvoice>(cfg, "GET", `/invoices/${encodeURIComponent(id)}`);
}

export function getPayment(cfg: MoyasarConfig, id: string): Promise<MoyasarPayment> {
  return call<MoyasarPayment>(cfg, "GET", `/payments/${encodeURIComponent(id)}`);
}

/** مقارنة بزمن ثابت حتى لا يكشف التوقيت موضع أول اختلاف. */
export function sameSecret(a: unknown, b: string): boolean {
  if (typeof a !== "string") return false;
  const x = new TextEncoder().encode(a);
  const y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) {
    diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  }
  return diff === 0;
}
