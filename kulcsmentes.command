#!/bin/bash
# Password-protected backup of the update signing key on an external drive.
#   double click                       save (asks for the drive and a password)
#   ./kulcsmentes.command restore FILE put the key back into the Keychain of a new Mac
# The key is never written to disk unencrypted, and the password is never stored or shown.
set -uo pipefail
SERVICE="Dumcsi podpis"
NAME="Dumcsi-kulcs.enc"
CIPHER=(-aes-256-cbc -md sha256 -pbkdf2 -iter 600000)
die() { echo; echo "HIBA: $1"; exit 1; }
decrypt() { /usr/bin/openssl enc -d "${CIPHER[@]}" -a -in "$1" -pass fd:3 3< <(printf '%s\n' "$PW") 2>/dev/null; }
current() { /usr/bin/security find-generic-password -s "$SERVICE" -a ed25519 -w 2>/dev/null; }

if [ "${1:-}" = restore ]; then
  FILE="${2:-}"; [ -f "$FILE" ] || die "Add meg a mentett fájlt: ./kulcsmentes.command restore /Volumes/PENDRIVE/$NAME"
  [ -z "$(current)" ] || die "Ezen a Macen már van „$SERVICE” kulcs, nem írom felül."
  read -r -s -p "A mentés jelszava: " PW; echo
  KEY="$(decrypt "$FILE")" || die "Rossz jelszó vagy sérült fájl."
  [[ "$KEY" =~ ^[A-Za-z0-9+/=]+$ ]] || die "Rossz jelszó vagy sérült fájl."
  printf 'add-generic-password -s "%s" -a ed25519 -l "Dumcsi - update signing key" -T /usr/bin/security -w "%s"\n' "$SERVICE" "$KEY" | /usr/bin/security -i
  [ "$(current)" = "$KEY" ] || die "A kulcs nem került be a Kulcskarikába."
  echo "KÉSZ: a kulcs visszakerült a Kulcskarikába."
  exit 0
fi

echo "Dumcsi: az aláírókulcs mentése pendrive-ra"
echo
KEY="$(current)"; [ -n "$KEY" ] || die "Nem találom a „$SERVICE” kulcsot a Kulcskarikában."
DEST="${1:-}"
if [ -z "$DEST" ]; then
  echo "Válaszd ki a pendrive-ot a megnyíló ablakban."
  DEST="$(/usr/bin/osascript -e 'POSIX path of (choose folder with prompt "Válaszd ki a pendrive-ot" default location (POSIX file "/Volumes"))' 2>/dev/null)" || die "Nem választottál pendrive-ot, nem mentettem semmit."
fi
DEST="$(cd "$DEST" 2>/dev/null && pwd -P)" || die "Nem érem el ezt a mappát."
case "$DEST" in /Volumes/?*) ;; *) die "Ez nem külső meghajtó. A mentés csak pendrive-ra mehet." ;; esac
FILE="$DEST/$NAME"
[ ! -e "$FILE" ] || die "Ezen a meghajtón már van $NAME, nem írom felül."
echo "Ide mentem: $DEST"
echo
echo "Adj meg egy legalább 10 karakteres jelszót. Gépelés közben nem látszik semmi, ez így jó."
read -r -s -p "Jelszó: " PW; echo
[ "${#PW}" -ge 10 ] || die "A jelszó túl rövid, nem mentettem semmit."
read -r -s -p "Jelszó még egyszer: " PW2; echo
[ "$PW" = "$PW2" ] || die "A két jelszó nem egyezik, nem mentettem semmit."
umask 077
printf '%s' "$KEY" | /usr/bin/openssl enc "${CIPHER[@]}" -salt -a -out "$FILE" -pass fd:3 3< <(printf '%s\n' "$PW") || { rm -f "$FILE"; die "Nem sikerült írni a pendrive-ra."; }
sync
[ "$(decrypt "$FILE")" = "$KEY" ] || { rm -f "$FILE"; die "Az ellenőrzés nem sikerült, a hibás fájlt töröltem."; }
cp "$0" "$DEST/kulcsmentes.command" 2>/dev/null
echo
echo "KÉSZ: a mentés elkészült, és vissza is olvastam a jelszavaddal."
echo "Vedd ki a pendrive-ot, tedd biztos helyre, a jelszót pedig őrizd külön tőle."
