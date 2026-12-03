#!/usr/bin/env bash
# Khoá Ed25519 ký bản cập nhật ClaudeHop (app ký ad-hoc, không có Developer ID, nên mọi gói release
# kèm chữ ký <gói>.sig và app chỉ cài gói khớp khoá công khai nhúng trong bản build).
# Khoá bí mật là secret UPDATE_SIGNING_KEY của repo (workflow release ký bằng nó); khoá công khai nằm
# trong Resources/UpdatePublicKey.txt và được scripts/stamp-version.sh nhúng vào cả ba bản build.
#
#   scripts/update-signing-key.sh generate [<key.pem>]       tạo cặp khoá (một lần), ghi khoá công khai
#                                                            vào Resources/UpdatePublicKey.txt + BuildInfo.swift
#   scripts/update-signing-key.sh public-key <key.pem>       in khoá công khai (base64 của 32 byte)
#   scripts/update-signing-key.sh sign <key.pem> <file>...   ghi <file>.sig (base64 của chữ ký 64 byte)
#   scripts/update-signing-key.sh verify <pubkey> <file>...  kiểm tra <file>.sig; <pubkey> là base64 hoặc file chứa nó
#
# Cần OpenSSL 3 (macOS: brew install openssl@3; /usr/bin/openssl của macOS là LibreSSL, không dùng được).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

find_openssl() {
  local candidate
  for candidate in "${OPENSSL:-}" /opt/homebrew/opt/openssl@3/bin/openssl /usr/local/opt/openssl@3/bin/openssl \
                   /opt/homebrew/bin/openssl /usr/local/bin/openssl "$(command -v openssl || true)"; do
    [[ -n "$candidate" && -x "$candidate" ]] || continue
    if "$candidate" version 2>/dev/null | grep -Eq '^OpenSSL [3-9]\.'; then echo "$candidate"; return; fi
  done
  echo "OpenSSL 3 not found (set OPENSSL=/path/to/openssl)." >&2
  exit 1
}
OPENSSL_BIN="$(find_openssl)"
ossl() { "$OPENSSL_BIN" "$@"; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

public_key() {
  ossl pkey -in "$1" -pubout -outform DER | tail -c 32 | ossl base64 -A
}

# Khoá công khai thô (32 byte) → PEM SubjectPublicKeyInfo cho openssl.
public_pem() {
  local raw="$1" out="$2"
  printf '\x30\x2a\x30\x05\x06\x03\x2b\x65\x70\x03\x21\x00' > "$TMP/spki.der"
  printf '%s' "$raw" | ossl base64 -d -A >> "$TMP/spki.der"
  [[ "$(wc -c < "$TMP/spki.der" | tr -d ' ')" == 44 ]] || { echo "Not an Ed25519 public key: $raw" >&2; exit 1; }
  ossl pkey -pubin -inform DER -in "$TMP/spki.der" -out "$out"
}

command="${1:-}"
shift || true
case "$command" in
  generate)
    key="${1:-$ROOT/claudehop-update-signing-key.pem}"
    [[ -e "$key" ]] && { echo "$key already exists; not overwriting it." >&2; exit 1; }
    (umask 077 && ossl genpkey -algorithm ed25519 -out "$key")
    public="$(public_key "$key")"
    printf '%s\n' "$public" > "$ROOT/Resources/UpdatePublicKey.txt"
    "$ROOT/scripts/stamp-version.sh" >/dev/null
    cat <<MSG
Private key: $key  (keep it secret; never commit it)
Public key:  $public
Written to Resources/UpdatePublicKey.txt and Sources/ClaudeHopCore/BuildInfo.swift — commit both.

Store the private key as the repository secret the release workflow signs with:
  gh secret set UPDATE_SIGNING_KEY --repo AINNATE/ClaudeHop < "$key"
Then keep a backup of $key somewhere safe and delete it from this folder. Without it, installed
copies can no longer verify (and therefore never receive) updates.
MSG
    ;;
  public-key)
    [[ $# == 1 ]] || { echo "Usage: $0 public-key <key.pem>" >&2; exit 2; }
    public_key "$1"; echo
    ;;
  sign)
    [[ $# -ge 2 ]] || { echo "Usage: $0 sign <key.pem> <file>..." >&2; exit 2; }
    key="$1"; shift
    for file in "$@"; do
      ossl pkeyutl -sign -inkey "$key" -rawin -in "$file" -out "$TMP/sig.bin"
      { ossl base64 -A -in "$TMP/sig.bin"; echo; } > "$file.sig"
      echo "Signed: $file.sig"
    done
    ;;
  verify)
    [[ $# -ge 2 ]] || { echo "Usage: $0 verify <public key or file> <file>..." >&2; exit 2; }
    raw="$1"; shift
    [[ -f "$raw" ]] && raw="$(tr -d '[:space:]' < "$raw")"
    public_pem "$raw" "$TMP/public.pem"
    for file in "$@"; do
      tr -d '[:space:]' < "$file.sig" | ossl base64 -d -A > "$TMP/sig.bin"
      ossl pkeyutl -verify -pubin -inkey "$TMP/public.pem" -rawin -in "$file" -sigfile "$TMP/sig.bin" >/dev/null \
        || { echo "BAD signature: $file" >&2; exit 1; }
      echo "Verified: $file"
    done
    ;;
  *)
    sed -n '2,14p' "$0"; exit 2 ;;
esac
