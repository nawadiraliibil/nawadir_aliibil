// أدوات ردود مشتركة لدوال الدفع. صيغة الخطأ كما في media-finalize: { code, details }.

export interface RpcResult {
  data: unknown;
  error: { message: string; details?: string | null } | null;
}

export type Rpc = (fn: string, args: Record<string, unknown>) => Promise<RpcResult>;

export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8" },
  });
}

export function fail(status: number, code: string, details: Record<string, unknown> = {}): Response {
  return json(status, { code, details });
}

const STATUS_BY_CODE: Record<string, number> = {
  AUTH_REQUIRED: 401,
  FORBIDDEN: 403,
  ACCOUNT_SUSPENDED: 403,
  NOT_FOUND: 404,
  INVALID_STATE: 409,
  RATE_LIMITED: 429,
  VALIDATION_FAILED: 400,
};

/** يحول خطأ دالة قاعدة البيانات (message = رمز العقد، details = JSON) إلى رد. */
export function rpcFailure(error: { message: string; details?: string | null }): Response {
  const code = /^[A-Z][A-Z0-9_]*$/.test(error.message) ? error.message : "INTERNAL_ERROR";
  let details: Record<string, unknown> = {};
  try {
    const parsed = error.details ? JSON.parse(error.details) : {};
    if (parsed && typeof parsed === "object") details = parsed as Record<string, unknown>;
  } catch {
    // نص حر: لا تفاصيل.
  }
  return fail(STATUS_BY_CODE[code] ?? 500, code, details);
}
