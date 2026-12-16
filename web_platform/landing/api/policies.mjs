// فهرس السياسات: /policies (إعادة كتابة في vercel.json). المنطق والقوالب في lib/policy-site.mjs.
import { handlePoliciesRequest } from '../lib/policy-site.mjs';

export default {
  async fetch(request) {
    return handlePoliciesRequest(request);
  },
};
