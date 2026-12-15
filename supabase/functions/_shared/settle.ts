// تسوية فاتورة: يجلب الفاتورة من ميسر بالمفتاح السري، فإن كان فيها دفعة مدفوعة يؤكد
// الاشتراك في قاعدة البيانات بالمبلغ والعملة اللذين أقرهما ميسر (لا ما في طلب وارد).
// المبلغ يقارن في complete_listing_payment بما طلبناه عند إنشاء الدفعة.
import { getInvoice, getPayment, type MoyasarConfig, MoyasarError } from "./moyasar.ts";

export interface PaymentStore {
  /** يستدعي public.complete_listing_payment بدور service_role. */
  complete(args: {
    /** null لدفعة داخل التطبيق بلا فاتورة. */
    invoiceId: string | null;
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

// دفعة داخل التطبيق: معرفها لدى ميسر هو معرف صف الدفعة (given_id). قد لا تكون وصلت
// ميسر أصلًا (فتح المستخدم الشاشة ولم يدفع) فيرد 404. دفعة الفاتورة تسوى بفاتورتها.
export async function settlePayment(
  cfg: MoyasarConfig,
  store: PaymentStore,
  paymentId: string,
): Promise<SettleResult> {
  let payment;
  try {
    payment = await getPayment(cfg, paymentId);
  } catch (e) {
    if (e instanceof MoyasarError && e.status === 404) return { paid: false };
    throw e;
  }
  if (payment.invoice_id) return settleInvoice(cfg, store, payment.invoice_id);
  if (payment.status !== "paid" || payment.id !== paymentId) return { paid: false };

  const { error, data } = await store.complete({
    invoiceId: null,
    paymentId,
    amount: payment.amount,
    currency: String(payment.currency).toUpperCase(),
  });
  if (error) return { paid: false, rejected: error.code };
  return { paid: true, data };
}
