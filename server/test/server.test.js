import assert from "node:assert/strict";
import { DatabaseSync } from "node:sqlite";
import { test } from "node:test";
import { clientKey, parseRequest, respond } from "../src/http.js";
import { LIMITS, Lookup } from "../src/lookup.js";

const HOUR = 3_600_000;
const item = (over = {}) => ({
  name: "DJ Airhorn ", slug: "dj-airhorn", sound: "https://www.myinstants.com/media/sounds/dj.mp3",
  color: "ff0000", image: null, description: "", tags: "", ...over,
});
const search = (q, page = 1) => ({ kind: "search", q, page });
const json = (data, init) => Response.json(data, init);
const list = (results = [item()], next = null) => json({ count: results.length, next, previous: null, results });

/// The Durable Object SQL API, over Node's SQLite.
function memorySQL() {
  const db = new DatabaseSync(":memory:");
  return { exec: (query, ...params) => { const rows = db.prepare(query).all(...params); return { toArray: () => rows }; } };
}

function setup(answer = () => list(), limits = {}, sql = memorySQL()) {
  const s = { time: 1_800_000_000_000, calls: [], answer, sql };
  const fetch = async (url, init) => { s.calls.push({ url, init }); return s.answer(url); };
  s.make = () => new Lookup({ sql, token: "secret", fetch, now: () => s.time, limits: { ...LIMITS, ...limits } });
  s.lookup = s.make();
  return s;
}

test("a search returns the app's fields and the next page", async () => {
  const s = setup(() => list([item()], "https://www.myinstants.com/api/v1/instants/?page=3"));
  assert.deepEqual(await s.lookup.get(search("air horn", 2), "a"), {
    status: 200,
    body: {
      sounds: [{
        name: "DJ Airhorn", slug: "dj-airhorn", audioURL: "https://www.myinstants.com/media/sounds/dj.mp3",
        pageURL: "https://www.myinstants.com/en/instant/dj-airhorn/", color: "#FF0000",
      }],
      nextPage: 3,
    },
  });
  assert.equal(s.calls[0].url, "https://www.myinstants.com/api/v1/instants/?name=air+horn&page=2");
  assert.equal(s.calls[0].init.headers.Authorization, "Token secret");
});

test("sounds hosted anywhere but MyInstants are dropped", async () => {
  const bad = ["https://evil.example/media/sounds/a.mp3", "http://www.myinstants.com/media/sounds/a.mp3", "https://www.myinstants.com/accounts/", "nope", null];
  const s = setup(() => list([...bad.map((sound) => item({ sound })), item({ color: "red" })]));
  const { body } = await s.lookup.get(search(""), "a");
  assert.equal(body.sounds.length, 1);
  assert.equal(body.sounds[0].color, null);
});

test("a repeated search is answered from the cache until it is a day old, even after a restart", async () => {
  const s = setup();
  await s.lookup.get(search("x"), "a");
  await s.make().get(search("x"), "b");
  s.time += LIMITS.fresh - 1;
  await s.lookup.get(search("x"), "a");
  assert.equal(s.calls.length, 1);
  s.time += 1;
  await s.lookup.get(search("x"), "a");
  assert.equal(s.calls.length, 2);
});

test("identical searches at the same moment share one request", async () => {
  const s = setup();
  const answers = await Promise.all([1, 2, 3].map((c) => s.lookup.get(search("x"), c)));
  assert.equal(s.calls.length, 1);
  assert.deepEqual(answers[0], answers[2]);
});

test("the hourly budget is never exceeded, survives a restart, and frees up again", async () => {
  const s = setup(undefined, { perHour: 3 });
  for (let i = 0; i < 3; i++) { await s.lookup.get(search(`q${i}`), `c${i}`); s.time += 1000; }
  const refused = await s.make().get(search("new"), "d");
  assert.deepEqual(refused, { status: 503, error: "busy", retryAfter: 3597 });
  assert.equal((await s.lookup.get(search("q0"), "d")).status, 200);
  assert.equal(s.calls.length, 3);
  s.time += 3597 * 1000;
  assert.equal((await s.lookup.get(search("new"), "d")).status, 200);
});

test("one client can't spend everyone's budget", async () => {
  const s = setup(undefined, { perClientHour: 2 });
  await s.lookup.get(search("1"), "greedy");
  await s.lookup.get(search("2"), "greedy");
  assert.deepEqual(await s.lookup.get(search("3"), "greedy"), { status: 429, error: "too_many_requests", retryAfter: 3600 });
  assert.equal((await s.lookup.get(search("3"), "other")).status, 200);
});

test("an old answer is used when MyInstants fails, then expires", async () => {
  const s = setup();
  await s.lookup.get(search("x"), "a");
  s.answer = () => { throw new TypeError("down"); };
  s.time += LIMITS.fresh;
  assert.equal((await s.lookup.get(search("x"), "a")).status, 200);
  s.time += LIMITS.keep;
  assert.deepEqual(await s.lookup.get(search("x"), "a"), { status: 502, error: "unavailable" });
});

test("a 429 from MyInstants pauses requests for as long as it says", async () => {
  const s = setup(() => json({}, { status: 429, headers: { "Retry-After": "120" } }));
  assert.deepEqual(await s.lookup.get(search("x"), "a"), { status: 503, error: "busy", retryAfter: 120 });
  s.answer = () => list();
  assert.equal((await s.make().get(search("y"), "a")).status, 503);
  assert.equal(s.calls.length, 1);
  s.time += 120_000;
  assert.equal((await s.lookup.get(search("y"), "a")).status, 200);
});

test("a rejected token or a changed format is an error and isn't cached", async () => {
  for (const answer of [() => json({}, { status: 401 }), () => json({ hello: 1 }), () => new Response("<html>"), () => json({}, { status: 302 })]) {
    const s = setup(answer);
    assert.deepEqual(await s.lookup.get(search("x"), "a"), { status: 502, error: "unavailable" });
    s.answer = () => list();
    assert.equal((await s.lookup.get(search("x"), "a")).status, 200);
  }
});

test("one sound by slug, and a missing one", async () => {
  const s = setup(() => json(item()));
  assert.equal((await s.lookup.get({ kind: "sound", slug: "dj-airhorn" }, "a")).body.name, "DJ Airhorn");
  s.answer = () => json({ detail: "none" }, { status: 404 });
  for (let i = 0; i < 2; i++) assert.deepEqual(await s.lookup.get({ kind: "sound", slug: "gone" }, "a"), { status: 404, error: "not_found" });
  assert.equal(s.calls.length, 2);
  assert.deepEqual((await s.lookup.get(search("x", 9), "a")).body, { sounds: [], nextPage: null });
});

test("the cache is trimmed to its size and age limits", async () => {
  const s = setup(undefined, { maxEntries: 2 });
  for (const q of ["1", "2", "3"]) { await s.lookup.get(search(q), "a"); s.time += 1; }
  assert.equal(s.sql.exec("SELECT COUNT(*) AS n FROM cache").toArray()[0].n, 2);
  s.time += LIMITS.keep + HOUR;
  await s.lookup.get(search("4"), "a");
  assert.equal(s.sql.exec("SELECT COUNT(*) AS n FROM cache").toArray()[0].n, 1);
});

test("requests are checked and tidied", () => {
  const parse = (path, method = "GET") => parseRequest(new Request(`https://x.test${path}`, { method }));
  assert.deepEqual(parse("/v1/sounds"), search(""));
  assert.deepEqual(parse("/v1/sounds?q=%20Air%20%20HORN&page=2"), search("air horn", 2));
  assert.deepEqual(parse("/v1/sounds/mlg-air-horn-_-"), { kind: "sound", slug: "mlg-air-horn-_-" });
  for (const [path, status] of [["/", 404], ["/v1/sounds/a/b", 404], ["/v1/sounds?page=0", 400], ["/v1/sounds?page=51", 400], ["/v1/sounds?page=x", 400],
    [`/v1/sounds?q=${"a".repeat(81)}`, 400], ["/v1/sounds/..%2Fadmin", 400], ["/v1/sounds/%E0%A4%A", 400]]) assert.equal(parse(path).status, status, path);
  assert.equal(parse("/v1/sounds", "POST").status, 405);
});

test("clients are counted by IPv4 address or IPv6 /64", () => {
  const key = (ip) => clientKey(new Request("https://x.test", { headers: ip ? { "CF-Connecting-IP": ip } : {} }));
  assert.equal(key("203.0.113.9"), "203.0.113.9");
  assert.equal(key("2001:db8:1:2:3:4:5:6"), "2001:db8:1:2");
  assert.equal(key("2001:db8:1:2::9"), "2001:db8:1:2");
  assert.equal(key("2001:db8::9"), "2001:db8:0:0");
  assert.equal(key(null), "unknown");
});

test("errors carry Retry-After", async () => {
  const response = respond({ status: 503, error: "busy", retryAfter: 60 });
  assert.equal(response.headers.get("Retry-After"), "60");
  assert.deepEqual(await response.json(), { error: "busy" });
});
