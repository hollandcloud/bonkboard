#!/usr/bin/env python3
"""A small App Store Connect API client: asc.py METHOD /v1/path [json-body-file | -]

Needs ASC_KEY_ID and ASC_ISSUER_ID in the environment; the key is read from
~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8. Signs with openssl, so it has no
Python dependencies. Prints the response JSON; exits 1 on an HTTP error.
"""
import base64, json, os, subprocess, sys, time, urllib.error, urllib.request

def b64(b): return base64.urlsafe_b64encode(b).rstrip(b"=")

def token():
    kid, iss = os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"]
    key = os.path.expanduser(f"~/.appstoreconnect/private_keys/AuthKey_{kid}.p8")
    head = b64(json.dumps({"alg": "ES256", "kid": kid, "typ": "JWT"}).encode())
    body = b64(json.dumps({"iss": iss, "iat": int(time.time()), "exp": int(time.time()) + 900, "aud": "appstoreconnect-v1"}).encode())
    der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key], input=head + b"." + body, capture_output=True, check=True).stdout
    # DER ECDSA signature -> the raw r||s that JWT wants
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    rl = der[i + 1]; r = der[i + 2:i + 2 + rl]; j = i + 2 + rl; sl = der[j + 1]; s = der[j + 2:j + 2 + sl]
    raw = r[-32:].rjust(32, b"\0") + s[-32:].rjust(32, b"\0")
    return (head + b"." + body + b"." + b64(raw)).decode()

def call(method, path, data=None):
    url = path if path.startswith("http") else "https://api.appstoreconnect.apple.com" + path
    req = urllib.request.Request(url, method=method, data=json.dumps(data).encode() if data is not None else None,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        raw = e.read()
        try: return e.code, json.loads(raw)
        except Exception: return e.code, {"raw": raw[:500].decode(errors="replace")}

if __name__ == "__main__":
    method, path = sys.argv[1], sys.argv[2]
    data = None
    if len(sys.argv) > 3: data = json.load(sys.stdin if sys.argv[3] == "-" else open(sys.argv[3]))
    status, out = call(method, path, data)
    print(json.dumps(out, indent=1))
    sys.exit(0 if status < 400 else 1)
