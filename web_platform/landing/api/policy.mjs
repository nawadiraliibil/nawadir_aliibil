// صفحة سياسة واحدة: /terms و/privacy و/refund-policy و/advertising-policy و/contact و/account-deletion
// (إعادة كتابة في vercel.json إلى /api/policy?slug=…). المنطق والقوالب في lib/policy-site.mjs.
import { handlePolicyRequest } from '../lib/policy-site.mjs';

export default {
  async fetch(request) {
    return handlePolicyRequest(request);
  },
};
