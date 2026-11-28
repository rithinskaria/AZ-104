#!/usr/bin/env python3
"""Run ON THE LAB VM: IMDS tokens stay in memory and are never printed."""
import argparse
import hashlib
import json
import sys
import time
import urllib.error
import urllib.parse
import urllib.request


def request(opener, url, *, headers=None, method="GET", body=None):
    req = urllib.request.Request(url, data=body, headers=headers or {}, method=method)
    try:
        with opener.open(req, timeout=15) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.read()


def token(audience):
    # IMDS must be reached directly, never through an HTTP proxy.
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    url = "http://169.254.169.254/metadata/identity/oauth2/token?" + urllib.parse.urlencode(
        {"api-version": "2018-02-01", "resource": audience}
    )
    for attempt in range(1, 7):
        status, body = request(opener, url, headers={"Metadata": "true"})
        if status == 200:
            return json.loads(body)["access_token"]
        if status not in (404, 410, 429, 500, 502, 503, 504) or attempt == 6:
            raise RuntimeError(f"IMDS token request failed: HTTP {status}; no token displayed")
        print(f"IMDS readiness retry {attempt}/6", flush=True)
        time.sleep(5)
    raise RuntimeError("IMDS not ready")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--storage-account", required=True)
    parser.add_argument("--storage-id", required=True)
    parser.add_argument("--container", required=True)
    parser.add_argument("--blob", required=True)
    parser.add_argument("--expected-sha256", required=True)
    parser.add_argument("--phase", choices=("before", "after"), required=True)
    args = parser.parse_args()
    if not args.storage_id.startswith("/subscriptions/"):
        parser.error("--storage-id must be the runtime ARM resource ID")
    opener = urllib.request.build_opener()
    arm_headers = {"Authorization": "Bearer " + token("https://management.azure.com/")}
    status, _ = request(
        opener, "https://management.azure.com" + args.storage_id + "?api-version=2025-01-01",
        headers=arm_headers,
    )
    print(f"ARM storage-account GET: {status} (expected 200)")
    ok = status == 200
    blob_headers = {
        "Authorization": "Bearer " + token("https://storage.azure.com/"),
        "x-ms-version": "2023-11-03",
    }
    endpoint = f"https://{args.storage_account}.blob.core.windows.net/{args.container}/"
    status, body = request(
        opener, endpoint + urllib.parse.quote(args.blob, safe=""), headers=blob_headers
    )
    expected = 403 if args.phase == "before" else 200
    print(f"Blob GET: {status} (expected {expected})")
    ok = ok and status == expected
    if status == 200:
        digest = hashlib.sha256(body).hexdigest()
        print(f"Downloaded SHA-256: {digest}")
        ok = ok and digest.lower() == args.expected_sha256.lower()
    # If misconfigured, never overwrite the fixture or an earlier probe.
    put_headers = dict(blob_headers, **{
        "x-ms-blob-type": "BlockBlob", "If-None-Match": "*", "Content-Type": "text/plain"
    })
    status, _ = request(
        opener, endpoint + "write-probe.txt", method="PUT",
        headers=put_headers, body=b"This write should have been denied.\n",
    )
    print(f"Blob PUT: {status} (expected 403)")
    ok = ok and status == 403
    if not ok:
        print("Checkpoint FAILED. Wait for RBAC propagation or inspect the scoped assignments.")
        return 1
    print(f"Checkpoint '{args.phase}' passed using the VM system identity, not your CLI login.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, RuntimeError) as error:
        # Never dump HTTP headers, request URLs with credentials, or token response bodies.
        print(f"Probe failed ({type(error).__name__}); check VM networking and IMDS readiness.", file=sys.stderr)
        sys.exit(1)
