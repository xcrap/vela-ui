"""Export an Apple Silicon app with a Developer ID signature and a stapled ticket."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile
import unicodedata

UI = Path(__file__).resolve().parents[1] / "ui"


def arguments():
    parser = argparse.ArgumentParser(prog="ui release", description=__doc__)
    parser.add_argument("entry", type=Path)
    parser.add_argument("-o", type=Path, required=True, metavar="NAME.zip")
    parser.add_argument("--id", required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--sign", required=True, help="Full Developer ID Application identity")
    parser.add_argument("--notary-profile", required=True, help="Existing notarytool Keychain profile")
    args = parser.parse_args()
    if not args.sign.startswith("Developer ID Application: ") or not args.sign.split(":", 1)[1].strip():
        parser.error("--sign needs a Developer ID Application identity")
    if not re.fullmatch(r"[0-9]{1,4}(?:\.[0-9]{1,2}){0,2}", args.version):
        parser.error("--version needs a numeric version such as 1.0 or 1.2.3")
    if not args.notary_profile.strip():
        parser.error("--notary-profile cannot be empty")
    args.o = args.o.absolute()
    if args.o.suffix != ".zip" or not args.o.stem.strip() or args.o.stem.startswith("."):
        parser.error("choose an output such as Vela Admin.zip")
    if args.o.exists() or args.o.is_symlink():
        parser.error(f"output already exists: {args.o}")
    return args


def run(*command):
    subprocess.run(command, check=True)


def identity(name):
    # codesign can misinterpret accented names. Match the complete Keychain
    # label first, then pass the unambiguous certificate fingerprint.
    listing = subprocess.check_output(["security", "find-identity", "-v", "-p", "codesigning"],
                                      encoding="utf-8")
    entries = re.findall(r'([A-Fa-f0-9]{40}) "([^"]+)"', listing)
    matches = {fingerprint for fingerprint, label in entries
               if unicodedata.normalize("NFC", label) == unicodedata.normalize("NFC", name)}
    if len(matches) != 1:
        raise ValueError("expected exactly one valid signing identity matching --sign")
    return matches.pop()


def release(args, stage):
    certificate = identity(args.sign)
    app = stage / (args.o.stem + ".app")
    run(UI, "app", args.entry, "-o", app, "--id", args.id)
    plist = app / "Contents/Info.plist"
    info = plistlib.loads(plist.read_bytes())
    info["CFBundleShortVersionString"] = info["CFBundleVersion"] = args.version
    plist.write_bytes(plistlib.dumps(info))
    run("codesign", "--force", "--options", "runtime", "--timestamp", "--sign", certificate, app)
    run("codesign", "--verify", "--deep", "--strict", app)

    archive = stage / args.o.name
    run("ditto", "-c", "-k", "--keepParent", app, archive)
    print(f"Submitting {archive.name} to Apple for notarization…", flush=True)
    reply = subprocess.check_output(["xcrun", "notarytool", "submit", archive, "--keychain-profile",
                                     args.notary_profile, "--wait", "--output-format", "json"])
    result = json.loads(reply)
    print(f"Apple submission {result['id']} • {result['status']}", flush=True)
    if result["status"] != "Accepted":
        raise ValueError("Apple did not accept the app. Retrieve the submission with xcrun notarytool log.")
    run("xcrun", "stapler", "staple", app)

    # Verify a fresh extraction of exactly the bytes that will be distributed.
    archive.unlink()
    run("ditto", "-c", "-k", "--keepParent", app, archive)
    run("ditto", "-x", "-k", archive, stage / "check")
    copy = stage / "check" / app.name
    run("xcrun", "stapler", "validate", copy)
    run("codesign", "--verify", "--deep", "--strict", copy)
    run("spctl", "--assess", "--type", "execute", "--verbose=4", copy)
    os.link(archive, args.o)
    print(f"Exported {args.o}")


if __name__ == "__main__":
    options = arguments()
    try:
        with tempfile.TemporaryDirectory(dir=options.o.parent, prefix=".vela-release-") as folder:
            release(options, Path(folder))
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"vela-ui: {error}")
