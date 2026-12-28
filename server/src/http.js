const MAX_QUERY = 80;
const MAX_PAGE = 50;

/// Turns a request into { kind: "search", q, page } or { kind: "sound", slug }, or { status, error }.
export function parseRequest(request) {
  const url = new URL(request.url);
  const slugMatch = url.pathname.match(/^\/v1\/sounds\/([^/]+)$/);
  if (url.pathname !== "/v1/sounds" && !slugMatch) return { status: 404, error: "not_found" };
  if (request.method !== "GET") return { status: 405, error: "method_not_allowed" };

  if (slugMatch) {
    let slug;
    try {
      slug = decodeURIComponent(slugMatch[1]);
    } catch {
      return { status: 400, error: "bad_slug" };
    }
    if (!/^[\p{L}\p{N}_-]{1,200}$/u.test(slug)) return { status: 400, error: "bad_slug" };
    return { kind: "sound", slug };
  }

  // Tidied so that "Air  Horn" and "air horn" share one cached answer.
  const q = (url.searchParams.get("q") ?? "").normalize("NFC").trim().replace(/\s+/g, " ").toLowerCase();
  if (q.length > MAX_QUERY) return { status: 400, error: "query_too_long" };
  const page = url.searchParams.get("page") ?? "1";
  if (!/^\d{1,3}$/.test(page) || +page < 1 || +page > MAX_PAGE) return { status: 400, error: "bad_page" };
  return { kind: "search", q, page: +page };
}

/// Who to count a request against: the IPv4 address, or the /64 an IPv6 address is in,
/// because one connection usually has a whole /64 to pick from.
export function clientKey(request) {
  const ip = request.headers.get("CF-Connecting-IP") ?? "unknown";
  if (!ip.includes(":")) return ip;
  const [head, tail] = ip.split("::");
  const groups = head.split(":").filter(Boolean);
  if (tail !== undefined) {
    const end = tail.split(":").filter(Boolean);
    while (groups.length + end.length < 8) groups.push("0");
    groups.push(...end);
  }
  return groups.slice(0, 4).map((g) => parseInt(g, 16).toString(16)).join(":");
}

export function respond({ status, body, error, retryAfter }) {
  const headers = { "Content-Type": "application/json", "X-Content-Type-Options": "nosniff", "Cache-Control": "no-store" };
  if (retryAfter) headers["Retry-After"] = String(retryAfter);
  if (status === 405) headers.Allow = "GET";
  return new Response(JSON.stringify(error ? { error } : body), { status, headers });
}
