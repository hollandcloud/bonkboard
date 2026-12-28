const SITE = "https://www.myinstants.com";
const MINUTE = 60_000;
const HOUR = 60 * MINUTE;

export const LIMITS = {
  /// MyInstants allows 100 requests an hour per token. The gap is for a request in flight and for testing by hand.
  perHour: 90,
  /// How much of that one client may use, so one person can't spend everyone's.
  perClientHour: 30,
  /// Answers are reused for a day, and for a week if MyInstants can't be asked.
  fresh: 24 * HOUR,
  keep: 7 * 24 * HOUR,
  maxEntries: 5000,
  timeout: 8000,
};

/// Answers searches from a cache, asking MyInstants only when it has to and never past the hourly limit.
export class Lookup {
  constructor({ sql, token, upstream, fetch = (...args) => globalThis.fetch(...args), now = Date.now, limits = LIMITS }) {
    Object.assign(this, { sql, token, fetch, now, limits });
    this.upstream = upstream || SITE;
    this.inFlight = new Map();
    /// Request times per client. In memory only: addresses are never written down.
    this.clients = new Map();
    this.sql.exec("CREATE TABLE IF NOT EXISTS cache (key TEXT PRIMARY KEY, at INTEGER NOT NULL, status INTEGER NOT NULL, body TEXT NOT NULL)");
    this.sql.exec("CREATE INDEX IF NOT EXISTS cache_at ON cache (at)");
    this.sql.exec("CREATE TABLE IF NOT EXISTS spent (at INTEGER NOT NULL)");
    this.sql.exec("CREATE TABLE IF NOT EXISTS pause (id INTEGER PRIMARY KEY, until INTEGER NOT NULL)");
  }

  async get(query, client) {
    const path = pathFor(query);
    const now = this.now();
    const [row] = this.sql.exec("SELECT at, status, body FROM cache WHERE key = ? AND at > ?", path, now - this.limits.keep).toArray();
    const cached = row && { status: row.status, ...JSON.parse(row.body) };
    if (row && now - row.at < this.limits.fresh) return cached;

    // People asking for the same thing at once share one request.
    const running = this.inFlight.get(path);
    if (running) return withFallback(await running, cached);

    const refusal = this.spend(client, now);
    if (refusal) return cached ?? refusal;
    const request = this.ask(query, path);
    this.inFlight.set(path, request);
    try {
      return withFallback(await request, cached);
    } finally {
      this.inFlight.delete(path);
    }
  }

  /// Records one request to MyInstants, or says why it can't be made.
  spend(client, now) {
    const since = now - HOUR;
    const [pause] = this.sql.exec("SELECT until FROM pause WHERE id = 1").toArray();
    if (pause && pause.until > now) return busy(503, pause.until - now);

    for (const [key, times] of this.clients) {
      const recent = times.filter((t) => t > since);
      if (recent.length) this.clients.set(key, recent);
      else this.clients.delete(key);
    }
    const mine = this.clients.get(client) ?? [];
    if (mine.length >= this.limits.perClientHour) return busy(429, mine[0] - since);

    this.sql.exec("DELETE FROM spent WHERE at <= ?", since);
    const [{ n, first }] = this.sql.exec("SELECT COUNT(*) AS n, MIN(at) AS first FROM spent").toArray();
    if (n >= this.limits.perHour) return busy(503, first - since);

    this.sql.exec("INSERT INTO spent (at) VALUES (?)", now);
    this.clients.set(client, [...mine, now]);
    return null;
  }

  async ask(query, path) {
    let response, data;
    try {
      response = await this.fetch(this.upstream + path, {
        headers: { Authorization: `Token ${this.token}`, Accept: "application/json", "User-Agent": "BonkBoard-Server/1.0" },
        redirect: "manual",
        signal: AbortSignal.timeout(this.limits.timeout),
      });
      if (response.status === 200) data = await response.json();
      else await response.body?.cancel();
    } catch (error) {
      console.error("MyInstants request failed:", error.name);
      return { status: 502, error: "unavailable" };
    }

    if (response.status === 429) {
      const wait = Math.min(HOUR, Math.max(MINUTE, (Number(response.headers.get("Retry-After")) || 600) * 1000));
      this.sql.exec("INSERT OR REPLACE INTO pause (id, until) VALUES (1, ?)", this.now() + wait);
      return busy(503, wait);
    }
    let answer;
    if (response.status === 404) {
      // For a search this means "past the last page".
      answer = query.kind === "sound" ? { status: 404, error: "not_found" } : { status: 200, body: { sounds: [], nextPage: null } };
    } else if (response.status === 200) {
      answer = query.kind === "sound" ? oneSound(data) : page(data, query.page);
    }
    if (!answer) {
      console.error("MyInstants answered", response.status);
      return { status: 502, error: "unavailable" };
    }
    this.store(path, answer);
    return answer;
  }

  store(path, { status, ...rest }) {
    const now = this.now();
    this.sql.exec("INSERT OR REPLACE INTO cache (key, at, status, body) VALUES (?, ?, ?, ?)", path, now, status, JSON.stringify(rest));
    this.sql.exec("DELETE FROM cache WHERE at <= ?", now - this.limits.keep);
    this.sql.exec("DELETE FROM cache WHERE key IN (SELECT key FROM cache ORDER BY at DESC LIMIT -1 OFFSET ?)", this.limits.maxEntries);
  }
}

function pathFor(query) {
  if (query.kind === "sound") return `/api/v1/instants/${encodeURIComponent(query.slug)}/`;
  const params = new URLSearchParams();
  if (query.q) params.set("name", query.q);
  params.set("page", String(query.page));
  return `/api/v1/instants/?${params}`;
}

function busy(status, wait) {
  return { status, error: status === 429 ? "too_many_requests" : "busy", retryAfter: Math.max(1, Math.ceil(wait / 1000)) };
}

/// An old answer beats an error, but not a real "not found".
function withFallback(answer, cached) {
  return answer.status >= 429 && cached ? cached : answer;
}

function page(data, number) {
  if (!Array.isArray(data?.results)) return null;
  return { status: 200, body: { sounds: data.results.map(sound).filter(Boolean), nextPage: data.next ? number + 1 : null } };
}

function oneSound(data) {
  const body = sound(data);
  return body && { status: 200, body };
}

/// The fields the app uses. Drops anything whose audio isn't a file on MyInstants, so the app
/// can't be pointed at another site.
function sound(item) {
  if (typeof item?.name !== "string" || typeof item.slug !== "string" || !item.slug) return null;
  let audio;
  try {
    audio = new URL(item.sound);
  } catch {
    return null;
  }
  if (audio.origin !== SITE || !audio.pathname.startsWith("/media/sounds/")) return null;
  const color = /^#?([0-9a-f]{6})$/i.exec(item.color ?? "");
  return {
    name: item.name.trim() || item.slug,
    slug: item.slug,
    audioURL: audio.href,
    pageURL: `${SITE}/en/instant/${encodeURIComponent(item.slug)}/`,
    color: color ? `#${color[1].toUpperCase()}` : null,
  };
}
