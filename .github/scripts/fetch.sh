#!/usr/bin/env bash
set -euo pipefail

dest=$1
[[ $KEYCLOAK_VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ $KEYCLOAK_SHA256 =~ ^[a-f0-9]{64}$ ]]
url="https://github.com/keycloak/keycloak/releases/download/$KEYCLOAK_VERSION/keycloak-$KEYCLOAK_VERSION.tar.gz"
archive="$dest/keycloak.tar.gz"
curl --fail --silent --show-error --location --proto '=https' --retry 3 "$url" -o "$archive"
echo "$KEYCLOAK_SHA256  $archive" | sha256sum -c -

# Use only the reviewed Keycloak Bot public key from https://www.keycloak.org/keys.
export GNUPGHOME
GNUPGHOME=$(mktemp -d)
trap 'rm -rf "$GNUPGHOME"' EXIT
curl --fail --silent --show-error --location --proto '=https' --retry 3 "$url.asc" -o "$GNUPGHOME/dist.asc"
gpg --batch --no-auto-key-retrieve --import .github/keycloak.asc
status=$(gpg --batch --no-auto-key-retrieve --status-fd 1 --verify "$GNUPGHOME/dist.asc" "$archive")
grep -qF '[GNUPG:] VALIDSIG 861AB50E8CC6611FB6BC01A6B8F12EA26FD6EEBA ' <<< "$status"
if grep -Eq ' (EXPKEYSIG|EXPSIG|REVKEYSIG) ' <<< "$status"; then exit 1; fi
