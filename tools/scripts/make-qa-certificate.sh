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
# Mac without Homebrew is LibreSSL 3.3.6, not OpenSSL — and LibreSSL honours
# `-pkeyopt ec_paramgen_curve:...` (the curve itself comes out right;
# requesting secp384r1 really does yield a 384-bit key, and omitting the
# option entirely fails outright with "no parameters set") but defaults
# `ec_param_enc` to `explicit`, writing the curve's field, generator and
# order inline instead of the short named-curve OID. Apple's
# Security.framework refuses to trust a certificate built on such a key, and
# `openssl verify` does not notice; only `security verify-cert` does
# (verified directly: the same certificate came back
# CSSMERR_TP_INVALID_CERTIFICATE from `security verify-cert` and OK from
# `openssl verify`, under LibreSSL 3.3.6). `openssl ecparam -name ...
# -genkey` defaults to named-curve encoding under both LibreSSL 3.3.6 and
# OpenSSL 3.6.3 (both checked directly, with `asn1parse` showing only
# `OBJECT :prime256v1` and no inline field/generator), so that is what
# generates the key; `openssl req -x509 -new -key` then signs it. The
# result is checked with `security verify-cert -p ssl` — the same trust
# evaluation `simctl keychain add-root-cert` performs — before this script
# ever reports success.
#
# Together this meets every requirement Apple's TLS stack has enforced since
# iOS 13: a subject alternative name (a bare Common Name is rejected), the
# serverAuth extended key usage, SHA-256, a named-curve EC key of at least
# 256 bits, and a validity period no longer than 825 days.
#
# Rerunnable: the key and certificate are generated into temporary files in
# the output directory. Only the certificate is independently checked
# (security verify-cert, above) before anything is installed; the key's
# pairing with it is not re-verified separately — it holds because
# `req -x509 -new -key` was given that exact key file. The two temporary
# files are then moved into place with two separate renames, not one atomic
# operation, so the previous key is staged aside first: if the
# certificate's rename fails after the key's rename has already
# succeeded — including a signal landing between the two — the previous key
# is put back, so the pair left on disk is never a key from this run
# against a certificate from the last one. A failure before that point (a
# refused QA_CERTIFICATE_DAYS, an openssl error, a certificate that fails
# security verify-cert) leaves any previous pair untouched from the start.
# A successful rerun still means telling the Simulator to trust the new
# certificate again — an old trust decision does not carry over.

set -euo pipefail

default_output_directory="tools/qa/certs"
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
Usage: ./tools/scripts/make-qa-certificate.sh [OUTPUT-DIRECTORY]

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
# directly. The certificate is verified before either temporary file is
# renamed into place (below); the key's own rename is staged with a backup
# of whatever key was already live, so a failure partway through the two
# renames restores that previous key rather than leaving it paired with a
# new certificate. See cleanup() for how the backup is used.
key_tmp="${key}.tmp"
certificate_tmp="${certificate}.tmp"
key_backup="${key}.prev"
key_had_previous=false
swap_started=false
swap_committed=false

cleanup() {
    # A partial swap is only possible once the key's rename has already
    # succeeded and the certificate's has not — including because a signal
    # arrived between the two. Put the previous key back in that case (or
    # remove the newly-installed one if there was no previous key), so the
    # pair on disk is never a key from this run against a certificate from
    # the last one.
    if $swap_started && ! $swap_committed; then
        if $key_had_previous; then
            mv -f "$key_backup" "$key" 2>/dev/null || true
        else
            rm -f "$key" 2>/dev/null || true
        fi
    fi
    rm -f "$key_tmp" "$certificate_tmp" "$key_backup"
}
trap cleanup EXIT

# The key is a private key for a certificate whose only purpose is a local
# QA loop, but a leaked private key is a leaked private key. Keep it
# unreadable to other accounts on this machine regardless of the caller's
# umask, then pin the mode explicitly so a permissive umask can't weaken it.
umask 077

# Two commands, not one `req -newkey ec`: see the header comment for why
# LibreSSL's default EC parameter encoding on that path cannot be trusted.
openssl ecparam -name "$key_curve" -genkey -noout -out "$key_tmp"
openssl req -x509 -new -key "$key_tmp" \
    -sha256 -days "$days" \
    -subj "/CN=localhost" \
    -addext "subjectAltName=${subject_alt_names}" \
    -addext "extendedKeyUsage=${extended_key_usage}" \
    -addext "keyUsage=${key_usage}" \
    -addext "basicConstraints=${basic_constraints}" \
    -out "$certificate_tmp"

verify_output=$(security verify-cert -c "$certificate_tmp" -r "$certificate_tmp" -p ssl 2>&1) || {
    echo "The generated certificate failed 'security verify-cert -p ssl' — the same trust evaluation 'simctl keychain add-root-cert' performs. Refusing to install it; the previous certificate, if any, is untouched." >&2
    printf '%s\n' "$verify_output" >&2
    exit 65
}

chmod 600 "$key_tmp"
chmod 644 "$certificate_tmp"

if [[ -e "$key" ]]; then
    key_had_previous=true
    cp -p "$key" "$key_backup"
fi

swap_started=true
mv -f "$key_tmp" "$key"
mv -f "$certificate_tmp" "$certificate"
swap_committed=true

echo "Certificate: $certificate"
echo "Key:         $key"
echo "Reminder: tell the iOS Simulator to trust this certificate again — a previous trust decision does not carry over to a regenerated file."
