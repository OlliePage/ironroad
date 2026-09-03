#!/usr/bin/env bash
#
# Generate the self-signed TLS certificate the QA server needs.
#
# The app refuses any endpoint that is not https:// (ConnectionSettings
# validates the scheme), so the QA server must terminate TLS, and the
# Simulator must be told to trust that certificate. mkcert is deliberately
# not used — it is not installed on this machine, and a Homebrew prerequisite
# for QA-ing the app is a dependency this rig should not carry.
#
# openssl on PATH is enough on its own, but only because the key and the
# certificate are generated as two separate commands. /usr/bin/openssl on a
# Mac without Homebrew is LibreSSL 3.3.6, not OpenSSL — and LibreSSL's
# `req -newkey ec -pkeyopt ec_paramgen_curve:...` silently ignores that
# option and writes explicit EC curve parameters instead of the named-curve
# OID. Apple's Security.framework refuses to trust a certificate built on
# such a key, and `openssl verify` does not notice; only `security
# verify-cert` does (verified directly: the same certificate came back
# CSSMERR_TP_INVALID_CERTIFICATE from `security verify-cert` and OK from
# `openssl verify`, under LibreSSL 3.3.6). `openssl ecparam -name ...
# -genkey` produces a named-curve key under both LibreSSL 3.3.6 and OpenSSL
# 3.6.3 (both checked directly), so that is what generates the key; `openssl
# req -x509 -new -key` then signs it. The result is checked with `security
# verify-cert -p ssl` — the same trust evaluation `simctl keychain
# add-root-cert` performs — before this script ever reports success.
#
# Together this meets every requirement Apple's TLS stack has enforced since
# iOS 13: a subject alternative name (a bare Common Name is rejected), the
# serverAuth extended key usage, SHA-256, a named-curve EC key of at least
# 256 bits, and a validity period no longer than 825 days.
#
# Rerunnable: the key and certificate are generated into temporary files in
# the output directory, checked, and only moved into place together once
# both exist and the certificate has passed its own trust check. A failed
# run — a refused QA_CERTIFICATE_DAYS, an openssl error, a certificate that
# fails security verify-cert — leaves any previously generated pair exactly
# as it was; it never leaves a new key paired with an old certificate or the
# reverse. A successful rerun still means telling the Simulator to trust the
# new certificate again — an old trust decision does not carry over.

set -euo pipefail

default_output_directory="qa/certs"
certificate_filename="localhost.crt"
key_filename="localhost.key"
default_days="825"
apple_max_days="825"
key_curve="prime256v1"
subject_alt_names="DNS:localhost,IP:127.0.0.1"
extended_key_usage="serverAuth"
key_usage="critical,digitalSignature,keyCertSign"
basic_constraints="critical,CA:TRUE"

usage() {
    cat >&2 <<EOF
Usage: ./scripts/make-qa-certificate.sh [OUTPUT-DIRECTORY]

Writes ${certificate_filename} and ${key_filename} into OUTPUT-DIRECTORY
(default: ${default_output_directory}), overwriting any certificate already
there. The key is written 0600.

Environment:
  QA_CERTIFICATE_DAYS  Validity period in days (default: ${default_days}).
                        Apple rejects a leaf certificate valid for more than
                        ${apple_max_days} days; values above that are refused.
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
    exit 0
fi

if [[ "$#" -gt 1 ]]; then
    usage
    exit 64
fi

output_directory="${1:-$default_output_directory}"
days="${QA_CERTIFICATE_DAYS:-$default_days}"

command -v openssl >/dev/null || {
    echo "openssl is required." >&2
    exit 69
}

command -v security >/dev/null || {
    echo "security is required (macOS Security.framework CLI)." >&2
    exit 69
}

if [[ ! "$days" =~ ^[0-9]+$ || "$days" -lt 1 ]]; then
    echo "QA_CERTIFICATE_DAYS must be a positive integer; got '$days'." >&2
    exit 64
fi

if [[ "$days" -gt "$apple_max_days" ]]; then
    echo "QA_CERTIFICATE_DAYS=$days exceeds Apple's ${apple_max_days}-day limit on certificate validity (enforced since iOS 13); refusing." >&2
    exit 64
fi

mkdir -p -- "$output_directory"
output_directory=$(cd -- "$output_directory" && pwd -P)

certificate="${output_directory}/${certificate_filename}"
key="${output_directory}/${key_filename}"

# Generate into temporary files beside the real ones, never the real ones
# directly. Either both temporary files are verified and moved into place
# together, or a failure below leaves whatever pair was already there
# (including none) completely alone.
key_tmp="${key}.tmp"
certificate_tmp="${certificate}.tmp"
trap 'rm -f "$key_tmp" "$certificate_tmp"' EXIT

# The key is a private key for a certificate whose only purpose is a local
# QA loop, but a leaked private key is a leaked private key. Keep it
# unreadable to other accounts on this machine regardless of the caller's
# umask, then pin the mode explicitly so a permissive umask can't weaken it.
umask 077

# Two commands, not one `req -newkey ec`: see the header comment for why
# LibreSSL's `-pkeyopt ec_paramgen_curve` on that path cannot be trusted.
openssl ecparam -name "$key_curve" -genkey -noout -out "$key_tmp"
openssl req -x509 -new -key "$key_tmp" \
    -sha256 -days "$days" \
    -subj "/CN=localhost" \
    -addext "subjectAltName=${subject_alt_names}" \
    -addext "extendedKeyUsage=${extended_key_usage}" \
    -addext "keyUsage=${key_usage}" \
    -addext "basicConstraints=${basic_constraints}" \
    -out "$certificate_tmp"

if ! security verify-cert -c "$certificate_tmp" -r "$certificate_tmp" -p ssl >/dev/null 2>&1; then
    echo "The generated certificate failed 'security verify-cert -p ssl' — the same trust evaluation 'simctl keychain add-root-cert' performs. Refusing to install it; the previous certificate, if any, is untouched." >&2
    exit 65
fi

chmod 600 "$key_tmp"
chmod 644 "$certificate_tmp"
mv -f "$key_tmp" "$key"
mv -f "$certificate_tmp" "$certificate"

echo "Certificate: $certificate"
echo "Key:         $key"
echo "Reminder: tell the iOS Simulator to trust this certificate again — a previous trust decision does not carry over to a regenerated file."
