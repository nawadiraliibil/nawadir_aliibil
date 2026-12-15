// يعمل بـNode 24 (`node --test supabase/functions/_shared/payments.test.ts`) وبـDeno (`deno test`).
// MOBILE-PAY-20261207: لم تُشغّل بعد في بيئة الكتابة (لا Node ولا Deno فيها).
import assert from "node:assert/strict";
import { test } from "node:test";

import { handle as confirm } from "../confirm-payment/handler.ts";
import { handle as create } from "../create-payment/handler.ts";
import { handle as webhook } from "../moyasar-webhook/handler.ts";
import type { RpcResult } from "./http.ts";
import { sameSecret } from "./moyasar.ts";

const LISTING = "4670cf73-a453-4293-927d-d97e0a512f14";
const USER = "00000000-0000-0000-0000-0000000000c1";
const INVOICE = "inv_1";

const ENV: Record<string, string> = {
  MOYASAR_SECRET_KEY: "sk_test_fake",
  MOYASAR_WEBHOOK_SECRET: "whsec-fake",
  SUPABASE_URL: "https://proj.supabase.co",
};

interface Fake {
  rpcCalls: { fn: string; args: Record<string, unknown> }[];
  fetchCalls: { url: string; method: string; body: unknown; auth: string | null }[];
}

function setup(opts: {
  rpc?: Record<string, RpcResult>;
  moyasar?: (url: string, method: string) => Response;
} = {}) {
  const fake: Fake = { rpcCalls: [], fetchCalls: [] };
  const rpcs: Record<string, RpcResult> = {
    begin_listing_payment: {
      data: { payment_id: "pay_1", amount_halalas: 2300, checkout_url: null },
      error: null,
    },
    attach_payment_invoice: { data: null, error: null },
    list_pending_payments: { data: [{ payment_id: "pay_1", invoice_id: INVOICE }], error: null },
    complete_listing_payment: {
      data: { paid_until: "2026-12-07T10:00:00Z", already_paid: false },
      error: null,
    },
    ...opts.rpc,
  };
  const deps = {
    env: (n: string) => ENV[n],
    now: () => 1_800_000_000_000,
    log: () => {},
    authenticate: async (a: string) => (a === "Bearer ok" ? USER : null),
    rpc: async (fn: string, args: Record<string, unknown>) => {
      fake.rpcCalls.push({ fn, args });
      return rpcs[fn] ?? { data: null, error: { message: "INTERNAL_ERROR" } };
    },
    fetch: (async (url: string, init: RequestInit) => {
      fake.fetchCalls.push({
        url,
        method: init.method ?? "GET",
        body: init.body ? JSON.parse(String(init.body)) : null,
        auth: new Headers(init.headers).get("Authorization"),
      });
      return opts.moyasar?.(url, init.method ?? "GET") ?? new Response("{}", { status: 404 });
    }) as typeof fetch,
  };
  return { fake, deps };
}

const post = (body: unknown, headers: Record<string, string> = {}) =>
  new Request("https://x.test/", {
    method: "POST",
    headers: { "Content-Type": "application/json", ...headers },
    body: JSON.stringify(body),
  });

const paidInvoice = (over: Record<string, unknown> = {}) =>
  Response.json({
    id: INVOICE,
    status: "paid",
    amount: 2300,
    currency: "SAR",
    payments: [{ id: "pm_1", status: "paid", amount: 2300, currency: "SAR" }],
    ...over,
  });

test("sameSecret: يطابق بالقيمة ويرفض غير النص", () => {
  assert.equal(sameSecret("abc", "abc"), true);
  assert.equal(sameSecret("abd", "abc"), false);
  assert.equal(sameSecret("ab", "abc"), false);
  assert.equal(sameSecret(undefined, "abc"), false);
});

test("create-payment: ينشئ فاتورة بـ2300 هللة ويعيد الرابط", async () => {
  const { fake, deps } = setup({
    moyasar: () => Response.json({ id: INVOICE, url: "https://checkout.moyasar.com/invoices/inv_1" }),
  });
  const res = await create(post({ listing_id: LISTING }, { Authorization: "Bearer ok" }), deps);
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), {
    payment_id: "pay_1",
    amount_halalas: 2300,
    checkout_url: "https://checkout.moyasar.com/invoices/inv_1",
  });
  const invoice = fake.fetchCalls[0];
  assert.equal(invoice.url, "https://api.moyasar.com/v1/invoices");
  assert.equal(invoice.auth, `Basic ${btoa("sk_test_fake:")}`);
  const body = invoice.body as Record<string, unknown>;
  assert.equal(body.amount, 2300);
  assert.equal(body.currency, "SAR");
  assert.equal(body.callback_url, "https://proj.supabase.co/functions/v1/moyasar-webhook");
  assert.equal(fake.rpcCalls[0].args.p_user, USER);
  assert.equal(fake.rpcCalls.at(-1)?.fn, "attach_payment_invoice");
});

test("create-payment: دفعة حديثة قائمة تعاد دون فاتورة جديدة", async () => {
  const { fake, deps } = setup({
    rpc: {
      begin_listing_payment: {
        data: { payment_id: "pay_1", amount_halalas: 2300, checkout_url: "https://checkout.moyasar.com/x" },
        error: null,
      },
    },
  });
  const res = await create(post({ listing_id: LISTING }, { Authorization: "Bearer ok" }), deps);
  assert.equal(res.status, 200);
  assert.equal(fake.fetchCalls.length, 0);
});

test("create-payment: بلا جلسة أو بمعرف سيئ أو خطأ عقد", async () => {
  const { deps } = setup();
  assert.equal((await create(post({ listing_id: LISTING }), deps)).status, 401);
  assert.equal((await create(post({ listing_id: LISTING }, { Authorization: "Bearer no" }), deps)).status, 401);
  assert.equal((await create(post({ listing_id: "x" }, { Authorization: "Bearer ok" }), deps)).status, 400);

  const notFound = setup({ rpc: { begin_listing_payment: { data: null, error: { message: "NOT_FOUND" } } } });
  const res = await create(post({ listing_id: LISTING }, { Authorization: "Bearer ok" }), notFound.deps);
  assert.equal(res.status, 404);
  assert.equal((await res.json()).code, "NOT_FOUND");
});

test("create-payment: فشل ميسر يعيد 502 ولا يربط الفاتورة", async () => {
  const { fake, deps } = setup({ moyasar: () => new Response("boom", { status: 500 }) });
  const res = await create(post({ listing_id: LISTING }, { Authorization: "Bearer ok" }), deps);
  assert.equal(res.status, 502);
  assert.equal(fake.rpcCalls.some((c) => c.fn === "attach_payment_invoice"), false);
});

test("webhook: سر خاطئ يرفض ولا يستعلم ميسر", async () => {
  const { fake, deps } = setup();
  const res = await webhook(post({ type: "payment_paid", secret_token: "bad", data: { invoice_id: INVOICE } }), deps);
  assert.equal(res.status, 401);
  assert.equal(fake.fetchCalls.length, 0);
  assert.equal(fake.rpcCalls.length, 0);
});

test("webhook: payment_paid يعيد جلب الفاتورة ويؤكد بمبلغ ميسر لا بمبلغ الطلب", async () => {
  const { fake, deps } = setup({ moyasar: () => paidInvoice() });
  const res = await webhook(
    post({ type: "payment_paid", secret_token: "whsec-fake", data: { id: "pm_1", invoice_id: INVOICE, amount: 1 } }),
    deps,
  );
  assert.equal(res.status, 200);
  assert.equal(fake.fetchCalls[0].url, `https://api.moyasar.com/v1/invoices/${INVOICE}`);
  const complete = fake.rpcCalls.find((c) => c.fn === "complete_listing_payment");
  assert.deepEqual(complete?.args, {
    p_invoice_id: INVOICE,
    p_moyasar_payment_id: "pm_1",
    p_amount: 2300,
    p_currency: "SAR",
  });
});

test("webhook: الفاتورة غير المدفوعة في ميسر لا تؤكد حتى لو ادعى الجسم ذلك", async () => {
  const { fake, deps } = setup({
    moyasar: () => paidInvoice({ status: "initiated", payments: [{ id: "pm_1", status: "failed", amount: 2300, currency: "SAR" }] }),
  });
  const res = await webhook(
    post({ type: "payment_paid", secret_token: "whsec-fake", data: { invoice_id: INVOICE } }),
    deps,
  );
  assert.equal(res.status, 200);
  assert.equal(fake.rpcCalls.length, 0);
});

test("webhook: أحداث أخرى تتجاهل، وتعطل ميسر يطلب إعادة الإرسال", async () => {
  const other = setup();
  const ignored = await webhook(post({ type: "payment_failed", secret_token: "whsec-fake", data: {} }), other.deps);
  assert.equal(ignored.status, 200);
  assert.equal(other.fake.fetchCalls.length, 0);

  const down = setup({ moyasar: () => new Response("", { status: 503 }) });
  const res = await webhook(
    post({ type: "payment_paid", secret_token: "whsec-fake", data: { invoice_id: INVOICE } }),
    down.deps,
  );
  assert.equal(res.status, 502);
});

test("webhook: مبلغ لا يطابق المطلوب يرفض من القاعدة ويرد 200 دون إعادة إرسال", async () => {
  const { deps } = setup({
    moyasar: () => paidInvoice(),
    rpc: { complete_listing_payment: { data: null, error: { message: "VALIDATION_FAILED" } } },
  });
  const res = await webhook(
    post({ type: "payment_paid", secret_token: "whsec-fake", data: { invoice_id: INVOICE } }),
    deps,
  );
  assert.equal(res.status, 200);
});

test("confirm-payment: يؤكد الفاتورة المدفوعة ويعيد موعد الانتهاء، وإلا paid=false", async () => {
  const paid = setup({ moyasar: () => paidInvoice() });
  const ok = await confirm(post({ listing_id: LISTING }, { Authorization: "Bearer ok" }), paid.deps);
  assert.deepEqual(await ok.json(), { paid: true, paid_until: "2026-12-07T10:00:00Z" });

  const unpaid = setup({ moyasar: () => paidInvoice({ status: "initiated", payments: [] }) });
  const no = await confirm(post({ listing_id: LISTING }, { Authorization: "Bearer ok" }), unpaid.deps);
  assert.deepEqual(await no.json(), { paid: false, paid_until: null });
});

const DIRECT = "7b0e4f3a-1111-4222-8333-944455556666";
const directPayment = (over: Record<string, unknown> = {}) =>
  Response.json({ id: DIRECT, status: "paid", amount: 2300, currency: "SAR", invoice_id: null, ...over });
const directPending: RpcResult = { data: [{ payment_id: DIRECT, invoice_id: null }], error: null };
const inApp = () => post({ listing_id: LISTING, in_app: true }, { Authorization: "Bearer ok" });

test("create-payment داخل التطبيق: يعيد المفتاح العام دون فاتورة", async () => {
  const { fake, deps } = setup();
  const env = { ...deps, env: (n: string) => ({ ...ENV, MOYASAR_PUBLISHABLE_KEY: "pk_test_fake" })[n] };
  const res = await create(inApp(), env);
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), {
    payment_id: "pay_1",
    amount_halalas: 2300,
    publishable_key: "pk_test_fake",
  });
  assert.equal(fake.rpcCalls[0].args.p_direct, true);
  assert.equal(fake.fetchCalls.length, 0);
});

test("create-payment داخل التطبيق: بلا مفتاح عام أو بمفتاح سري مكانه يرفض", async () => {
  for (const key of [undefined, "sk_test_fake"]) {
    const { fake, deps } = setup();
    const env = { ...deps, env: (n: string) => ({ ...ENV, MOYASAR_PUBLISHABLE_KEY: key })[n] };
    const res = await create(inApp(), env);
    assert.equal(res.status, 500);
    assert.equal(fake.rpcCalls.length, 0);
    assert.equal((await res.text()).includes("sk_test"), false);
  }
});

test("confirm-payment: دفعة داخل التطبيق تؤكد بلا فاتورة، و404 يعني لم تدفع", async () => {
  const paid = setup({ rpc: { list_pending_payments: directPending }, moyasar: () => directPayment() });
  const ok = await confirm(post({ listing_id: LISTING }, { Authorization: "Bearer ok" }), paid.deps);
  assert.equal((await ok.json()).paid, true);
  assert.equal(paid.fake.fetchCalls[0].url, `https://api.moyasar.com/v1/payments/${DIRECT}`);
  assert.deepEqual(paid.fake.rpcCalls.at(-1)?.args, {
    p_invoice_id: null,
    p_moyasar_payment_id: DIRECT,
    p_amount: 2300,
    p_currency: "SAR",
  });

  for (const moyasar of [() => new Response("{}", { status: 404 }), () => directPayment({ status: "failed" })]) {
    const unpaid = setup({ rpc: { list_pending_payments: directPending }, moyasar });
    const no = await confirm(post({ listing_id: LISTING }, { Authorization: "Bearer ok" }), unpaid.deps);
    assert.deepEqual(await no.json(), { paid: false, paid_until: null });
    assert.equal(unpaid.fake.rpcCalls.some((c) => c.fn === "complete_listing_payment"), false);
  }
});

test("webhook: دفعة داخل التطبيق تؤكد بما يعيده ميسر", async () => {
  const { fake, deps } = setup({ moyasar: () => directPayment() });
  const res = await webhook(
    post({ type: "payment_paid", secret_token: "whsec-fake", data: { id: DIRECT, amount: 1 } }),
    deps,
  );
  assert.equal(res.status, 200);
  assert.equal(fake.rpcCalls[0].args.p_invoice_id, null);
  assert.equal(fake.rpcCalls[0].args.p_amount, 2300);
});
