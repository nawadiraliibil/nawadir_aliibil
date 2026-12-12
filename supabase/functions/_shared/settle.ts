// تسوية فاتورة: يجلب الفاتورة من ميسر بالمفتاح السري، فإن كان فيها دفعة مدفوعة يؤكد
// الاشتراك في قاعدة البيانات بالمبلغ والعملة اللذين أقرهما ميسر (لا ما في طلب وارد).
// المبلغ يقارن في complete_listing_payment بما طلبناه عند إنشاء الدفعة.
import { getInvoice, type MoyasarConfig } from "./moyasar.ts";

export interface PaymentStore {
  /** يستدعي public.complete_listing_payment بدور service_role. */
  complete(args: {
    invoiceId: string;
    paymentId: string;
    amount: number;
    currency: string;
  }): Promise<{ error?: { code: string } | null; data?: unknown }>;
}

export type SettleResult =
  | { paid: false }
  | { paid: true; data: unknown }
  | { paid: false; rejected: string };

export async function settleInvoice(
  cfg: MoyasarConfig,
  store: PaymentStore,
  invoiceId: string,
): Promise<SettleResult> {
  const invoice = await getInvoice(cfg, invoiceId);
  const paid = (invoice.payments ?? []).find((p) => p.status === "paid");
  if (!paid || invoice.id !== invoiceId) return { paid: false };

  const { error, data } = await store.complete({
    invoiceId,
    paymentId: paid.id,
    amount: paid.amount,
    currency: String(paid.currency).toUpperCase(),
  });
  if (error) return { paid: false, rejected: error.code };
  return { paid: true, data };
}
