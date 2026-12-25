#!/bin/bash
# Local builds only. Import a non-exportable signing key in the login keychain.
set -euo pipefail
export LC_ALL=C
name='UbersichtBatteries Local Code Signing'
keychain="$HOME/Library/Keychains/login.keychain-db"
die() { echo "$*" >&2; exit 1; }
identity() {
  local matches
  matches=$(/usr/bin/security find-identity -p codesigning "$keychain" |
    awk -F'"' -v label="$name" '$2 == label {print $1}' | awk '{print $2}' | sort -u)
  [[ "$matches" =~ ^[A-Fa-f0-9]{40}$ ]] ||
    die "Expected exactly one '$name' signing identity in your login keychain. Run bash signing.sh setup if it is missing."
  printf '%s\n' "$matches"
}
create_identity() {
  [[ -f "$keychain" ]] || die "Login keychain not found."
  if /usr/bin/security find-certificate -c "$name" "$keychain" >/dev/null 2>&1; then
    identity >/dev/null
    echo "Local signing for Make macOS Yours is already set up."
    return
  fi
  umask 077
  set +x
  set +a
  local pair
  pair=$(/usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -sha256 -days 3650 \
    -config /dev/stdin -keyout /dev/stdout <<EOF
[req]
prompt=no
distinguished_name=subject
x509_extensions=sign
[subject]
CN=$name
[sign]
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
subjectKeyIdentifier=hash
EOF
  )
  /usr/bin/security import /dev/stdin -f pemseq -k "$keychain" -x -T /usr/bin/codesign <<<"$pair"
  unset pair
  identity >/dev/null
}
verify_bundle() {
  local path="$1" bundle_id="$2" expected actual
  expected="identifier \"$bundle_id\" and certificate leaf = H\"$fingerprint\""
  /usr/bin/codesign --verify --strict --deep -R="$expected" "$path"
  actual=$(/usr/bin/codesign -d -r- "$path" 2>&1 | sed -n 's/^designated => //p')
  [[ "$actual" == "$expected" ]] || die "Signing requirement changed for $bundle_id. Update canceled."
}
case "${1:-}" in
  setup) create_identity ;;
  identity) identity ;;
  sign)
    signer=$(identity)
    /usr/bin/codesign -f -s "$signer" --keychain "$keychain" --timestamp=none "$2/Contents/Frameworks/MediaRemoteAdapter.framework"
    /usr/bin/codesign -f -s "$signer" --keychain "$keychain" --timestamp=none \
      --entitlements "$3" "$2/Contents/PlugIns/ChargeWidget.appex"
    /usr/bin/codesign -f -s "$signer" --keychain "$keychain" --timestamp=none "$2" ;;
  verify)
    fingerprint=$(identity | tr 'A-F' 'a-f')
    verify_bundle "$2" local.uebersicht.Power
    verify_bundle "$2/Contents/PlugIns/ChargeWidget.appex" local.uebersicht.Power.ChargeWidget ;;
  *) die "Usage: bash signing.sh setup | identity | sign APP ENTITLEMENTS | verify APP" ;;
esac
