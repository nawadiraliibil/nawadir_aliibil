// moyasar-webhook — MOBILE-PAY-20261207 (TEAM-DEC-019)
// يستدعيه ميسر بعد الدفع (حدث payment_paid) إلى:
//   https://<project>.supabase.co/functions/v1/moyasar-webhook
// ولا يحمل JWT، لذلك تنشر الدالة بـ`verify_jwt = false` (config.toml) ويحميها أمران:
//   1) `secret_token` في الجسم يطابق MOYASAR_WEBHOOK_SECRET (يضبط في لوحة ميسر عند إنشاء الويبهوك)
//   2) لا نصدق الجسم أصلًا: نعيد جلب الفاتورة أو الدفعة من ميسر بالمفتاح السري، ونمدد الاشتراك من
//      الدفعة المؤكدة هناك بمبلغها وعملتها.
//
// الأسرار: MOYASAR_SECRET_KEY، MOYASAR_WEBHOOK_SECRET.
// الردود: 200 للأحداث المقبولة أو غير المعنية (لا إعادة إرسال)، 401 لسر خاطئ،
//         502 حين نريد أن يعيد ميسر المحاولة (تعذر الوصول لميسر أو لقاعدة البيانات).
import { type MoyasarConfig, MoyasarError, sameSecret } from "../_shared/moyasar.ts";
import { settleInvoice, settlePayment } from "../_shared/settle.ts";
import { fail, json, type Rpc } from "../_shared/http.ts";

export interface Deps {
  env(name: string): string | undefined;
  fetch: typeof fetch;
  log(line: string): void;
  rpc: Rpc;
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== "POST") return fail(405, "METHOD_NOT_ALLOWED");

  const secretKey = deps.env("MOYASAR_SECRET_KEY");
  const webhookSecret = deps.env("MOYASAR_WEBHOOK_SECRET");
  if (!secretKey || !webhookSecret) {
    deps.log("moyasar-webhook: أسرار غير مضبوطة");
    return fail(500, "INTERNAL_ERROR", { reason: "payments_not_configured" });
  }

  let event: { type?: unknown; secret_token?: unknown; data?: Record<string, unknown> };
  try {
    event = await req.json();
  } catch {
    return fail(400, "VALIDATION_FAILED", { fields: ["body"] });
  }
  if (!sameSecret(event?.secret_token, webhookSecret)) {
    deps.log("moyasar-webhook: رفض: secret_token خاطئ");
    return fail(401, "AUTH_REQUIRED");
  }

  // غير الدفع الناجح لا يغير شيئًا (الفاشل يعيد المستخدم المحاولة على الفاتورة نفسها).
  if (event.type !== "payment_paid") return json(200, { ok: true, ignored: event.type ?? null });

  const cfg: MoyasarConfig = { secretKey, fetch: deps.fetch };
  const data = event.data ?? {};
  try {
    const invoiceId = typeof data.invoice_id === "string" && data.invoice_id ? data.invoice_id : null;
    const paymentId = typeof data.id === "string" && data.id ? data.id : null;
    if (!invoiceId && !paymentId) return json(200, { ok: true, ignored: "no_payment" });

    const store = {
      complete: async (a: { invoiceId: string | null; paymentId: string; amount: number; currency: string }) => {
        const r = await deps.rpc("complete_listing_payment", {
          p_invoice_id: a.invoiceId,
          p_moyasar_payment_id: a.paymentId,
          p_amount: a.amount,
          p_currency: a.currency,
        });
        // خطأ قاعدة بيانات غير رمز عقد (مثل انقطاع الاتصال) يعاد ليعيد ميسر المحاولة.
        if (r.error && !/^[A-Z][A-Z0-9_]*$/.test(r.error.message)) throw new Error(r.error.message);
        return { data: r.data, error: r.error ? { code: r.error.message } : null };
      },
    };
    // بلا فاتورة: دفعة داخل التطبيق (أو دفعة فاتورة لم يذكر الحدث فاتورتها).
    const result = invoiceId
      ? await settleInvoice(cfg, store, invoiceId)
      : await settlePayment(cfg, store, paymentId!);
    if ("rejected" in result) {
      // فاتورة ليست لنا (حساب ميسر مشترك) أو مبلغ غير مطابق: لا فائدة من إعادة الإرسال.
      deps.log(`moyasar-webhook: لم تؤكد الدفعة (${result.rejected})`);
    }
    return json(200, { ok: true });
  } catch (e) {
    deps.log(`moyasar-webhook: فشل مؤقت (${e instanceof MoyasarError ? e.status : "db"})`);
    return fail(502, "INTERNAL_ERROR", { reason: "temporary_failure" });
  }
}
