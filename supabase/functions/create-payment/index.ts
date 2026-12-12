import { handle } from "./handler.ts";
import { adminRpc, authenticate } from "../_shared/runtime.ts";

const rpc = adminRpc();
Deno.serve((req: Request) =>
  handle(req, {
    env: (name) => Deno.env.get(name),
    fetch,
    now: () => Date.now(),
    log: (line) => console.log(line),
    authenticate,
    rpc,
  })
);
