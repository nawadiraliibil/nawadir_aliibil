// confirm-payment — MOBILE-PAY-20261207 (TEAM-DEC-019)
// يستدعيها التطبيق بجلسة المالك حين يعود من صفحة الدفع: POST { "listing_id": "<uuid>" }.
// تتحقق من دفعات الإعلان المعلقة (فواتير أو دفعات داخل التطبيق) لدى ميسر، فإن دفعت تمدد الاشتراك. شبكة أمان بجانب
// ويبهوك ميسر (المسار الأساسي)؛ كلاهما يمر بالدالة نفسها فلا يمدد مرتين.
//
// الرد: 200 { paid: boolean, paid_until: string | null } | { code, details }.
import { type MoyasarConfig, MoyasarError } from "../_shared/moyasar.ts";
import { settleInvoice, settlePayment } from "../_shared/settle.ts";
import { fail, json, type Rpc, rpcFailure, UUID } from "../_shared/http.ts";

export interface Deps {
  env(name: string): string | undefined;
  fetch: typeof fetch;
  log(line: string): void;
  authenticate(authorization: string): Promise<string | null>;
  rpc: Rpc;
}

const MAX_PENDING = 5;

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== "POST") return fail(405, "METHOD_NOT_ALLOWED");

  const authorization = req.headers.get("Authorization");
  if (!authorization) return fail(401, "AUTH_REQUIRED");

  let listingId: unknown;
  try {
    listingId = (await req.json())?.listing_id;
  } catch {
    return fail(400, "VALIDATION_FAILED", { fields: ["listing_id"] });
  }
  if (typeof listingId !== "string" || !UUID.test(listingId)) {
    return fail(400, "VALIDATION_FAILED", { fields: ["listing_id"] });
  }

  const secretKey = deps.env("MOYASAR_SECRET_KEY");
  if (!secretKey) return fail(500, "INTERNAL_ERROR", { reason: "payments_not_configured" });

  const userId = await deps.authenticate(authorization);
  if (!userId) return fail(401, "AUTH_REQUIRED");

  const pending = await deps.rpc("list_pending_payments", { p_user: userId, p_listing_id: listingId });
  if (pending.error) return rpcFailure(pending.error);
  const payments = (pending.data as { payment_id: string; invoice_id: string | null }[])
    .slice(0, MAX_PENDING);

  const cfg: MoyasarConfig = { secretKey, fetch: deps.fetch };
  const store = {
    complete: async (a: { invoiceId: string | null; paymentId: string; amount: number; currency: string }) => {
      const r = await deps.rpc("complete_listing_payment", {
        p_invoice_id: a.invoiceId,
        p_moyasar_payment_id: a.paymentId,
        p_amount: a.amount,
        p_currency: a.currency,
      });
      return { data: r.data, error: r.error ? { code: r.error.message } : null };
    },
  };

  for (const { payment_id, invoice_id } of payments) {
    try {
      const result = invoice_id
        ? await settleInvoice(cfg, store, invoice_id)
        : await settlePayment(cfg, store, payment_id);
      if (result.paid) {
        const paidUntil = (result.data as { paid_until?: string } | null)?.paid_until ?? null;
        return json(200, { paid: true, paid_until: paidUntil });
      }
      if ("rejected" in result) deps.log(`confirm-payment: رفض التأكيد (${result.rejected})`);
    } catch (e) {
      deps.log(`confirm-payment: تعذر التحقق (${e instanceof MoyasarError ? e.status : "?"})`);
      return fail(502, "INTERNAL_ERROR", { reason: "provider_unavailable" });
    }
  }
  return json(200, { paid: false, paid_until: null });
}
