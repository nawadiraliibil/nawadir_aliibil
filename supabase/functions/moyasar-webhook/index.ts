import { handle } from "./handler.ts";
import { adminRpc } from "../_shared/runtime.ts";

const rpc = adminRpc();
Deno.serve((req: Request) =>
  handle(req, {
    env: (name) => Deno.env.get(name),
    fetch,
    log: (line) => console.log(line),
    rpc,
  })
);
