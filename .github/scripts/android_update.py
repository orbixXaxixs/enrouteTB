#!/usr/bin/env python3
"""Check signed APK identity and update compatibility; never inspect private keys."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

PACKAGE = "de.akaflieg_freiburg.enroute.niederberg"
TEST_PACKAGE = PACKAGE + ".test"
STABLE_TEST_PACKAGE = TEST_PACKAGE + ".stable"
MAX_VERSION = 2_100_000_000


def version_code(run, attempt):
    if run < 1 or not 1 <= attempt <= 99:
        raise ValueError("Invalid run number or attempt (1..99). Start a new run instead.")
    code = 10_000_000 + 100 * run + attempt
    if code > MAX_VERSION:
        raise ValueError("Android versionCode limit reached; revise allocation.")
    return code


def fingerprint(value):
    value = value.strip().replace(":", "").lower()
    if not re.fullmatch(r"[a-f0-9]{64}", value):
        raise ValueError("Expected a SHA-256 certificate fingerprint (64 hex digits).")
    return value


def inspect(apk, tools):
    def execute(tool, *args):
        return subprocess.run([str(Path(tools) / tool), *args, str(apk)],
                              check=True, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True).stdout
    cert = execute("apksigner", "verify", "--print-certs")
    signers = re.findall(r"^Signer #\d+ certificate SHA-256 digest: (\S+)\s*$", cert, re.M)
    if len(signers) != 1:
        raise ValueError(f"{apk}: expected exactly one verified APK signer, found {len(signers)}.")
    badging = execute("aapt", "dump", "badging")
    match = re.search(r"^package: name='([^']+)' versionCode='(\d+)' versionName='([^']*)'", badging, re.M)
    if not match:
        raise ValueError(f"{apk}: cannot read package/version.")
    package, code, name = match.groups()
    abi = re.search(r"^native-code: (.*)$", badging, re.M)
    sdk = re.search(r"^sdkVersion:'(\d+)'", badging, re.M)
    digest = hashlib.sha256()
    with Path(apk).open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return dict(package=package, versionCode=int(code), versionName=name,
                signerSha256=fingerprint(signers[0]), apkSha256=digest.hexdigest(),
                minSdk=int(sdk[1]) if sdk else None,
                abis=re.findall(r"'([^']+)'", abi[1]) if abi else [])


def validate(candidate, expected_cert, expected_code, package=PACKAGE):
    if candidate["package"] != package:
        raise ValueError(f"Wrong package: {candidate['package']}; expected {package}.")
    if candidate["signerSha256"] != fingerprint(expected_cert):
        raise ValueError("APK signing certificate differs from pinned certificate; never uninstall to bypass.")
    if candidate["versionCode"] != expected_code or not 0 < expected_code <= MAX_VERSION:
        raise ValueError(f"Incorrect versionCode: {candidate['versionCode']}; expected {expected_code}.")
    if "arm64-v8a" not in candidate["abis"] or candidate["minSdk"] != 28:
        raise ValueError("Unexpected ABI or minimum Android SDK.")


def compare(previous, candidate, allow_new_identity=False):
    if previous["package"] != candidate["package"]:
        raise ValueError("Package ID changed; Android cannot update the installed app.")
    if previous["versionCode"] >= candidate["versionCode"]:
        raise ValueError(f"versionCode must increase: {previous['versionCode']} -> {candidate['versionCode']}.")
    if previous["signerSha256"] != candidate["signerSha256"] and not allow_new_identity:
        raise ValueError("Certificate mismatch: Android rejects an in-place update (INSTALL_FAILED_UPDATE_INCOMPATIBLE). "
                         "Recover the original key; do not uninstall or clear app data.")
    if previous["minSdk"] and candidate["minSdk"] and candidate["minSdk"] > previous["minSdk"]:
        raise ValueError("Minimum Android version increased.")
    if not set(previous["abis"]).issubset(candidate["abis"]):
        raise ValueError("Previously supported ABI is missing.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tools", default=os.environ.get("ANDROID_SDK_ROOT", "") + "/build-tools/36.0.0")
    sub = parser.add_subparsers(dest="command", required=True)
    number = sub.add_parser("version")
    number.add_argument("run", type=int)
    number.add_argument("attempt", type=int)
    info = sub.add_parser("inspect")
    info.add_argument("apk")
    verify = sub.add_parser("verify")
    verify.add_argument("apk")
    verify.add_argument("--cert", required=True)
    verify.add_argument("--code", required=True, type=int)
    verify.add_argument("--package", default=PACKAGE, choices=[PACKAGE, TEST_PACKAGE, STABLE_TEST_PACKAGE])
    check = sub.add_parser("check")
    check.add_argument("apk")
    check.add_argument("--previous", required=True)
    check.add_argument("--cert", required=True)
    check.add_argument("--package", default=PACKAGE, choices=[PACKAGE, TEST_PACKAGE, STABLE_TEST_PACKAGE])
    check.add_argument("--code", required=True, type=int)
    check.add_argument("--allow-new-identity", action="store_true")
    args = parser.parse_args()
    if args.command == "version":
        print(version_code(args.run, args.attempt))
        return
    candidate = inspect(args.apk, args.tools)
    if args.command in ("verify", "check"):
        validate(candidate, args.cert, args.code, args.package)
    if args.command == "check":
        previous = inspect(args.previous, args.tools)
        compare(previous, candidate, args.allow_new_identity)
    print(json.dumps(candidate, indent=2, sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"Android update check failed: {error}", file=sys.stderr)
        sys.exit(1)
