import { DurableObject } from "cloudflare:workers";
import { Lookup } from "./lookup.js";
import { clientKey, parseRequest, respond } from "./http.js";

/// The one instance that talks to MyInstants. Being a single object is what makes the hourly
/// budget and the cache shared by everyone.
export class Catalog extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.lookup = new Lookup({ sql: ctx.storage.sql, token: env.MYINSTANTS_TOKEN, upstream: env.UPSTREAM });
  }

  get(query, client) {
    return this.lookup.get(query, client);
  }
}

export default {
  async fetch(request, env) {
    const query = parseRequest(request);
    if (query.error) return respond(query);
    try {
      return respond(await env.CATALOG.getByName("main").get(query, clientKey(request)));
    } catch (error) {
      console.error("catalog failed:", error.message);
      return respond({ status: 502, error: "unavailable" });
    }
  },
};
