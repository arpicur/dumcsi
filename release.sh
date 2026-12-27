#!/bin/bash
# Build, sign and publish the version in version.conf as a GitHub release.
# Before running: raise VERSION and BUILD, edit release_notes/*.txt, commit and push.
#   ./release.sh            publish
#   PUBLISH=0 ./release.sh  only build into dist/
# The Ed25519 private key lives only in the macOS Keychain ("Dumcsi podpis"). Never replace it:
# installed copies would refuse every later update.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$PATH:$HOME/.local/bin"
source ./version.conf
REPO="arpicur/dumcsi"
KC() { security find-generic-password -s "Dumcsi podpis" -a ed25519 -w; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p vfs && : > vfs/empty.modulemap
printf '{ "version": 0, "case-sensitive": "false", "roots": [ { "type": "file", "name": "/Library/Developer/CommandLineTools/usr/include/swift/module.modulemap", "external-contents": "%s" } ] }' "$PWD/vfs/empty.modulemap" > "$T/overlay.yaml"
swiftc -O -vfsoverlay "$T/overlay.yaml" sign.swift -o "$T/sign"
if [ ! -f public_key.txt ]; then
  # First run only
  if ! KC >/dev/null 2>&1; then
    "$T/sign" genkey "$T/new.key" >/dev/null
    printf 'add-generic-password -s "Dumcsi podpis" -a ed25519 -l "Dumcsi - update signing key" -T /usr/bin/security -w "%s"\n' "$(tr -d '\n' < "$T/new.key")" | security -i
    rm -f "$T/new.key"
  fi
  KC | "$T/sign" pubkey - > public_key.txt
fi
[ "$(KC | "$T/sign" pubkey -)" = "$(cat public_key.txt)" ] || { echo "ERROR: Keychain key does not match public_key.txt" >&2; exit 1; }
./build.sh
mkdir -p dist; rm -f dist/Dumcsi.zip dist/update.json
ditto -c -k --norsrc --keepParent build/Dumcsi.app dist/Dumcsi.zip
SIG="$(KC | "$T/sign" sign - dist/Dumcsi.zip)"
python3 - "$VERSION" "$BUILD" "$REPO" "$SIG" <<'PY'
import json, sys
v, b, repo, sig = sys.argv[1:]
notes = {l: open(f"release_notes/{l}.txt", encoding="utf-8").read().strip() for l in ("hu", "sk", "en")}
json.dump({"version": v, "build": int(b), "url": f"https://github.com/{repo}/releases/download/v{v}/Dumcsi.zip",
           "signature": sig, "notes": notes["hu"], "notesByLanguage": notes},
          open("dist/update.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
PY
[ "${PUBLISH:-1}" = 1 ] || { echo "Built only: dist/"; exit 0; }
[ -z "$(git status --porcelain)" ] || { echo "ERROR: commit your changes first" >&2; exit 1; }
git fetch -q origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "ERROR: push first" >&2; exit 1; }
awk 'FNR==1 && NR>1 {print ""} {print}' release_notes/hu.txt release_notes/sk.txt release_notes/en.txt > dist/notes.txt
gh release create "v$VERSION" dist/Dumcsi.zip dist/update.json --repo "$REPO" --target "$(git rev-parse HEAD)" --title "Dumcsi $VERSION" --notes-file dist/notes.txt
