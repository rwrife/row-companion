#!/usr/bin/env python3
"""Fail-closed helpers for the signed App Store/TestFlight release workflow."""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import time
import urllib.parse
import urllib.error
import urllib.request


BUNDLE_ID = "com.infinityball.rowcompanion"
SECRET_NAMES = ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY_P8", "ASC_TEAM_ID")
MARKETING_RE = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+(?:[-+][A-Za-z0-9.-]+)?")
BUILD_RE = re.compile(r"[0-9]+(?:\.[0-9]+)*")


def fail(message):
    print("Release prerequisite failed: " + message, file=sys.stderr)
    raise SystemExit(1)


def validate_input(args):
    if args.bundle != BUNDLE_ID:
        fail("unexpected bundle; required " + BUNDLE_ID)
    if not MARKETING_RE.fullmatch(args.marketing_version):
        fail("invalid marketing version")
    if not BUILD_RE.fullmatch(args.build_number):
        fail("invalid build number")
    print("Release inputs match required bundle and version shape")


def check_project(args):
    text = Path(args.project).read_text()
    count = text.count("PRODUCT_BUNDLE_IDENTIFIER = " + args.bundle + ";")
    if args.bundle != BUNDLE_ID:
        fail("unexpected bundle")
    if count == 0:
        fail("bundle identifier missing from Xcode project")
    if "CURRENT_PROJECT_VERSION = 1;" not in text:
        fail("project build-number setting missing")
    print("Xcode project bundle identifier contract passed")


def secret_present(args):
    value = os.environ.get(args.name)
    if not value:
        print("missing")
        return 1
    print("present")
    return 0


def validate_p8(args):
    path = Path(args.path)
    if not path.is_file():
        fail("App Store Connect API key file missing")
    mode = path.stat().st_mode & 0o777
    if mode != 0o600:
        fail("App Store Connect API key is not mode 600")
    pem = path.read_text(errors="replace")
    if "BEGIN PRIVATE KEY" not in pem and "BEGIN EC PRIVATE KEY" not in pem:
        fail("App Store Connect API key is not a PKCS8 private key")
    print("Restricted API key shape and mode-600 permissions passed")


def b64url(value):
    if isinstance(value, str):
        value = value.encode()
    return base64.urlsafe_b64encode(value).rstrip(b"=")


def asc_token(key_id, issuer, p8_path, lifetime=1200):
    now = int(time.time())
    header = b64url(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"},
                               separators=(",", ":")))
    payload = b64url(json.dumps({"iss": issuer, "iat": now, "exp": now + lifetime,
                                 "aud": "appstoreconnect-v1"},
                                separators=(",", ":")))
    signing_input = header + b"." + payload
    from tempfile import NamedTemporaryFile
    import subprocess
    with NamedTemporaryFile(suffix=".der", delete=True) as der:
        with NamedTemporaryFile(suffix=".input", delete=True) as signed:
            signed.write(signing_input)
            signed.flush()
            subprocess.run([
                "openssl", "dgst", "-sha256", "-sign", str(p8_path),
                "-out", der.name, signed.name
            ], check=True, capture_output=True)
            der_signature = Path(der.name).read_bytes()
    signature = der_to_raw_es256(der_signature)
    return (signing_input + b"." + b64url(signature)).decode()


def der_to_raw_es256(signature):
    """Convert an OpenSSL DER ECDSA signature to the R||S form used by JWT ES256."""
    offset = 0
    if len(signature) < 8 or signature[0] != 0x30:
        fail("App Store Connect signing key produced an invalid ECDSA signature")
    offset = 2
    if signature[1] & 0x80:
        fail("App Store Connect signing key produced an unsupported ECDSA signature")

    values = []
    for _ in range(2):
        if signature[offset] != 0x02:
            fail("App Store Connect signing key produced an invalid ECDSA signature")
        length = signature[offset + 1]
        offset += 2
        value = signature[offset:offset + length]
        offset += length
        value = value.lstrip(b"\x00")
        values.append(value.rjust(32, b"\x00"))
    if offset != len(signature):
        fail("App Store Connect signing key produced an invalid ECDSA signature")
    return values[0] + values[1]


def asc_get(token, path):
    request = urllib.request.Request(
        "https://api.appstoreconnect.apple.com" + path,
        headers={"Authorization": "Bearer " + token, "Accept": "application/json"},
    )
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)
    except urllib.error.HTTPError as exc:
        body = exc.read(2000).decode("replace")
        fail("App Store Connect API HTTP {}: {}".format(exc.code, body))
    except urllib.error.URLError as exc:
        fail("App Store Connect API unreachable: " + str(exc.reason))


def verify_app_record(args):
    token = asc_token(args.key_id, args.issuer, args.p8)
    query = urllib.parse.urlencode({"filter[bundleId]": args.bundle,
                                    "limit": 1})
    result = asc_get(token, "/v1/apps?" + query)
    apps = result.get("data", [])
    if len(apps) != 1:
        fail("App Store app record missing or ambiguous for " + args.bundle)
    app = apps[0]
    app_id = app.get("id")
    if not app_id:
        fail("App Store app record lacks its API identifier")
    agreements = asc_get(token, "/v1/apps/" + app_id)
    if agreements.get("data", {}).get("type") != "apps":
        fail("App Store app record verification returned an unexpected response")
    print("App Store app record and API access passed")
    print("Exact app record API identifier: " + app_id)


def find_build(args):
    token = asc_token(args.key_id, args.issuer, args.p8)
    app_query = urllib.parse.urlencode({"filter[bundleId]": args.bundle, "limit": 1})
    app_result = asc_get(token, "/v1/apps?" + app_query)
    apps = app_result.get("data", [])
    if len(apps) != 1:
        fail("App Store app record missing for " + args.bundle)
    app_id = apps[0]["id"]
    build_query = urllib.parse.urlencode({
        "filter[app]": app_id,
        "filter[preReleaseVersion.version]": args.marketing_version,
        "filter[version]": args.build_number,
        "limit": 200,
        "sort": "-uploadedDate",
    })
    result = asc_get(token, "/v1/builds?" + build_query)
    return result.get("data", [])


def wait_processing(args):
    deadline = time.time() + args.timeout_seconds
    while time.time() < deadline:
        builds = find_build(args)
        for build in builds:
            attributes = build.get("attributes", {})
            state = attributes.get("processingState")
            if state == "VALID":
                print("Exact build is valid and available in App Store Connect")
                print("Build API identifier: " + str(build.get("id")))
                return
            if state == "INVALID":
                fail("uploaded build is invalid in App Store Connect")
        print("Exact build not valid yet; processing")
        time.sleep(args.poll_seconds)
    fail("timed out waiting for exact build processing")


def evidence(args):
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "commit": args.commit,
        "bundleId": args.bundle,
        "marketingVersion": args.marketing_version,
        "buildNumber": args.build_number,
        "xcode": "Xcode 26.0.1 (build 17A400)",
        "sdkMinimum": "iOS 26",
        "releaseWorkflow": "signed TestFlight release",
        "workflowStatus": "exact outcome is only valid after this workflow run succeeds",
        "credentialNames": list(SECRET_NAMES),
        "retainedArtifacts": ["RowCompanion.ipa", "SHA256 checksums", "sanitized evidence"],
        "unmetManualGates": [
            "App Store app-record prerequisites and agreements",
            "distribution certificate and provisioning profile availability",
            "real archive/export/upload",
            "TestFlight processing",
            "physical-device evidence",
            "App Store manual submission approval",
        ],
    }
    output.write_text(json.dumps(payload, indent=2) + "\n")
    print("Wrote sanitized release evidence")


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("validate-input")
    p.add_argument("--bundle", required=True)
    p.add_argument("--marketing-version", required=True)
    p.add_argument("--build-number", required=True)
    p.set_defaults(func=validate_input)

    p = sub.add_parser("check-project")
    p.add_argument("--project", required=True)
    p.add_argument("--bundle", required=True)
    p.set_defaults(func=check_project)

    p = sub.add_parser("secret-present")
    p.add_argument("name")
    p.set_defaults(func=secret_present)

    p = sub.add_parser("validate-p8")
    p.add_argument("--path", required=True)
    p.set_defaults(func=validate_p8)

    p = sub.add_parser("verify-app-record")
    p.add_argument("--p8", required=True)
    p.add_argument("--key-id", required=True)
    p.add_argument("--issuer", required=True)
    p.add_argument("--team", required=True)
    p.add_argument("--bundle", required=True)
    p.set_defaults(func=verify_app_record)

    p = sub.add_parser("wait-processing")
    p.add_argument("--p8", required=True)
    p.add_argument("--key-id", required=True)
    p.add_argument("--issuer", required=True)
    p.add_argument("--bundle", required=True)
    p.add_argument("--marketing-version", required=True)
    p.add_argument("--build-number", required=True)
    p.add_argument("--timeout-seconds", type=int, required=True)
    p.add_argument("--poll-seconds", type=int, required=True)
    p.set_defaults(func=wait_processing)

    p = sub.add_parser("evidence")
    p.add_argument("--commit", required=True)
    p.add_argument("--bundle", required=True)
    p.add_argument("--marketing-version", required=True)
    p.add_argument("--build-number", required=True)
    p.add_argument("--output", required=True)
    p.set_defaults(func=evidence)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
