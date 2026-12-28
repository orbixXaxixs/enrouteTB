#!/usr/bin/env python3
"""Run locally as the NBG repository administrator, never inside CI."""
import argparse
import base64
import getpass
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

REPO = "orbixXaxixs/enrouteTB"
# Stable alias and keystore path for migration/recovery; branding is NBG.
ALIAS = "niederberg"
BASELINE = "52082007487"  # last verified legacy artifact
KEY_NAMES = ("ANDROID_KEYSTORE_BASE64", "ANDROID_KEYSTORE_PASSWORD",
             "ANDROID_KEY_ALIAS", "ANDROID_KEY_PASSWORD")
PIN = "ANDROID_SIGNING_CERT_SHA256"
MIGRATION = "ANDROID_SIGNING_MIGRATION"
BASELINE_VAR = "ANDROID_UPDATE_BASELINE_RUN_ID"


def gh(*args, data=None, capture=False):
    return subprocess.run(["gh", *args, "--repo", REPO], input=data,
                          stdout=subprocess.PIPE if capture else None,
                          check=True).stdout


def keytool(*args, password):
    env = os.environ.copy()
    env["ENROUTE_KEYTOOL_PASSWORD"] = password
    return subprocess.run(["keytool", *args, "-storepass:env", "ENROUTE_KEYTOOL_PASSWORD"],
                          env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True).stdout


def local_path(path):
    path = path.expanduser().resolve()
    for parent in (path.parent, *path.parents):
        if (parent / ".git").exists():
            raise ValueError("Choose a keystore location outside every Git working tree.")
    return path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--keystore", type=Path,
                        default=Path.home()/".enroute-niederberg-signing"/"enroute-niederberg.p12")
    args = parser.parse_args()
    for program in ("gh", "keytool"):
        if not shutil.which(program):
            raise ValueError(f"{program} is required (GitHub CLI and JDK).")
    # Check authentication and existing names before creating or replacing anything.
    existing = {x["name"] for x in json.loads(gh("secret", "list", "--json", "name", capture=True))}
    variables = {x["name"]: x["value"] for x in json.loads(gh("variable", "list", "--json", "name,value", capture=True))}
    if set(KEY_NAMES).issubset(existing) and PIN in variables:
        raise ValueError("Signing is already configured. This setup will not rotate or overwrite an established key.")
    if existing.intersection(KEY_NAMES) and PIN not in variables:
        raise ValueError("Partial credentials without a certificate pin: inspect the configuration manually.")
    path = local_path(args.keystore)
    if PIN in variables and not path.is_file():
        raise ValueError("A certificate is already pinned. Recover its original local keystore; do not generate another.")
    print("Repository:", REPO)
    print("Encrypted keystore:", path)
    print("The initial APK uses a NEW signing identity. The old app cannot update in place.")
    print("Only proceed if you accept a one-time clean installation (old app-private data will be lost on uninstall).")
    if input("Type NEW KEY to continue: ").strip() != "NEW KEY":
        print("Cancelled; nothing changed.")
        return
    password = getpass.getpass("Keystore password (keep it in your password manager): ")
    if len(password) < 16:
        raise ValueError("Choose a password with at least 16 characters.")
    if not path.exists():
        if password != getpass.getpass("Repeat password: "):
            raise ValueError("Passwords differ.")
        path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        # New file only; no key generation over an existing store.
        old_umask = os.umask(0o077)
        try:
            keytool("-genkeypair", "-keystore", str(path), "-storetype", "PKCS12",
                    "-alias", ALIAS, "-keyalg", "RSA", "-keysize", "3072",
                    "-validity", "10000", "-dname", "CN=Enroute NBG",
                    password=password)
        finally:
            os.umask(old_umask)
        if os.name == "posix":
            path.chmod(0o600)
    certificate = keytool("-exportcert", "-keystore", str(path), "-storetype", "PKCS12",
                          "-alias", ALIAS, password=password)
    if not certificate:
        raise ValueError("Cannot export the public certificate.")
    digest = hashlib.sha256(certificate).hexdigest()
    if PIN in variables and variables[PIN].lower() != digest:
        raise ValueError("Local key does not match the existing certificate pin. Nothing uploaded.")
    print("Public certificate SHA-256:", digest)
    print("Keep a separate secure offline copy of the encrypted keystore and retain its password.")
    if input("Type UPLOAD to store these credentials in GitHub Actions Secrets: ").strip() != "UPLOAD":
        print("Cancelled; the local encrypted key is retained.")
        return
    # Public pin first: an interrupted upload can be resumed using the same keystore.
    for name, value in ((PIN, digest), (BASELINE_VAR, BASELINE), (MIGRATION, "acknowledged")):
        gh("variable", "set", name, "--body", value)
    secrets = (base64.b64encode(path.read_bytes()), password.encode(), ALIAS.encode(), password.encode())
    for name, value in zip(KEY_NAMES, secrets):
        # gh encrypts secrets locally before uploading. Never pass them in arguments or print them.
        gh("secret", "set", name, data=value)
    verified = {x["name"] for x in json.loads(gh("secret", "list", "--json", "name", capture=True))}
    if not set(KEY_NAMES).issubset(verified):
        raise ValueError("GitHub did not report all four credentials.")
    print("Configured all four GitHub Actions secrets and public signing variables.")
    print("Start a new Android NBG build on branch nbg; keep the old app until a verified APK is ready.")
    print("After the first successful build, remove ANDROID_SIGNING_MIGRATION from repository variables.")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        # A failed keytool call may leave a local keystore; never delete it or print captured stderr.
        print("Setup stopped:", error, file=sys.stderr)
        print("Keep the local keystore; inspect repository configuration before retrying.", file=sys.stderr)
        sys.exit(1)
