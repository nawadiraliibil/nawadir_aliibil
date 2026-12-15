// create-payment — MOBILE-PAY-20261207 (TEAM-DEC-019)
// يستدعيها التطبيق بجلسة المالك: POST { "listing_id": "<uuid>" }.
// تبدأ دفعة اشتراك للإعلان (مبلغها من payment_settings)، وتنشئ فاتورة ميسر مستضافة،
// وتعيد رابط صفحة الدفع ليفتحه التطبيق في المتصفح. لا تمر بيانات البطاقة بنا.
//
// الرد: 200 { payment_id, amount_halalas, checkout_url } | { code, details } برموز العقد.
//
// الدفع داخل التطبيق (MOBILE-PAY-INAPP-20261212): POST { "listing_id", "in_app": true }.
// لا فاتورة؛ الرد { payment_id, amount_halalas, publishable_key }، ويدفع التطبيق لدى ميسر
// مباشرة بـgiven_id = payment_id، فلا تمر بيانات البطاقة بنا.
//
// الأسرار (supabase secrets set):
//   MOYASAR_SECRET_KEY   المفتاح السري sk_test_… أو sk_live_…
//   MOYASAR_PUBLISHABLE_KEY  المفتاح العام pk_test_… أو pk_live_… (للدفع داخل التطبيق)
//   PAYMENT_RETURN_URL   اختياري؛ https لصفحة العودة بعد الدفع (الافتراضي https://nawaderalibil.com/)
import { createInvoice, type MoyasarConfig, MoyasarError } from "../_shared/moyasar.ts";
import { fail, json, type Rpc, rpcFailure, UUID } from "../_shared/http.ts";

export interface Deps {
  env(name: string): string | undefined;
  fetch: typeof fetch;
  now(): number;
  log(line: string): void;
  /** معرف المستخدم من ترويسة Authorization، أو null إن لم تصح. */
  authenticate(authorization: string): Promise<string | null>;
  rpc: Rpc;
}

const INVOICE_TTL_MS = 24 * 60 * 60 * 1000;

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== "POST") return fail(405, "METHOD_NOT_ALLOWED");

  const authorization = req.headers.get("Authorization");
  if (!authorization) return fail(401, "AUTH_REQUIRED");

  let listingId: unknown;
  let inApp = false;
  try {
    const body = await req.json();
    listingId = body?.listing_id;
    inApp = body?.in_app === true;
  } catch {
    return fail(400, "VALIDATION_FAILED", { fields: ["listing_id"] });
  }
  if (typeof listingId !== "string" || !UUID.test(listingId)) {
    return fail(400, "VALIDATION_FAILED", { fields: ["listing_id"] });
  }

  const secretKey = deps.env("MOYASAR_SECRET_KEY");
  if (!secretKey) {
    deps.log("create-payment: MOYASAR_SECRET_KEY غير مضبوط");
    return fail(500, "INTERNAL_ERROR", { reason: "payments_not_configured" });
  }

  // البادئة تمنع إرسال المفتاح السري للتطبيق إن وضع مكان العام بالخطأ.
  const publishableKey = deps.env("MOYASAR_PUBLISHABLE_KEY");
  if (inApp && !publishableKey?.startsWith("pk_")) {
    deps.log("create-payment: MOYASAR_PUBLISHABLE_KEY غير مضبوط");
    return fail(500, "INTERNAL_ERROR", { reason: "payments_not_configured" });
  }

  const userId = await deps.authenticate(authorization);
  if (!userId) return fail(401, "AUTH_REQUIRED");

  const begun = await deps.rpc("begin_listing_payment", {
    p_user: userId,
    p_listing_id: listingId,
    ...(inApp ? { p_direct: true } : {}),
  });
  if (begun.error) return rpcFailure(begun.error);
  const payment = begun.data as {
    payment_id: string;
    amount_halalas: number;
    checkout_url: string | null;
  };
  if (inApp) {
    return json(200, {
      payment_id: payment.payment_id,
      amount_halalas: payment.amount_halalas,
      publishable_key: publishableKey,
    });
  }
  if (payment.checkout_url) {
    return json(200, {
      payment_id: payment.payment_id,
      amount_halalas: payment.amount_halalas,
      checkout_url: payment.checkout_url,
    });
  }

  const supabaseUrl = deps.env("SUPABASE_URL");
  if (!supabaseUrl) return fail(500, "INTERNAL_ERROR", { reason: "payments_not_configured" });
  const returnUrl = deps.env("PAYMENT_RETURN_URL") ?? "https://nawaderalibil.com/";
  const cfg: MoyasarConfig = { secretKey, fetch: deps.fetch };

  let invoice;
  try {
    invoice = await createInvoice(cfg, {
      amount: payment.amount_halalas,
      currency: "SAR",
      description: "اشتراك شهري لإعلان — نوادر الإبل",
      callbackUrl: `${supabaseUrl}/functions/v1/moyasar-webhook`,
      successUrl: returnUrl,
      backUrl: returnUrl,
      expiredAt: new Date(deps.now() + INVOICE_TTL_MS).toISOString(),
      metadata: { payment_id: payment.payment_id, listing_id: listingId },
    });
  } catch (e) {
    deps.log(`create-payment: فشل إنشاء الفاتورة (${e instanceof MoyasarError ? e.status : "?"})`);
    return fail(502, "INTERNAL_ERROR", { reason: "provider_unavailable" });
  }
  if (!invoice.id || typeof invoice.url !== "string" || !invoice.url.startsWith("https://")) {
    deps.log("create-payment: رد فاتورة غير متوقع");
    return fail(502, "INTERNAL_ERROR", { reason: "provider_bad_response" });
  }

  const attached = await deps.rpc("attach_payment_invoice", {
    p_payment_id: payment.payment_id,
    p_invoice_id: invoice.id,
    p_checkout_url: invoice.url,
  });
  if (attached.error) return rpcFailure(attached.error);

  return json(200, {
    payment_id: payment.payment_id,
    amount_halalas: payment.amount_halalas,
    checkout_url: invoice.url,
  });
}
