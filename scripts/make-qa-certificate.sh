#!/usr/bin/env bash
#
# Generate the self-signed TLS certificate the QA server needs.
#
# The app refuses any endpoint that is not https:// (ConnectionSettings
# validates the scheme), so the QA server must terminate TLS, and the
# Simulator must be told to trust that certificate. mkcert is deliberately
# not used — it is not installed on this machine, and a Homebrew prerequisite
# for QA-ing the app is a dependency this rig should not carry. openssl,
# found on PATH, is enough on its own: it can produce a certificate meeting
# every requirement Apple's TLS stack has enforced since iOS 13 — a subject
# alternative name (a bare Common Name is rejected), the serverAuth extended
# key usage, SHA-256, an EC key of at least 256 bits, and a validity period
# no longer than 825 days.
#
# Rerunnable: overwrites the two named output files in place and reminds you
# that a Simulator's earlier trust decision does not carry over to a
# regenerated certificate. Deletes nothing, including on failure.

set -euo pipefail

default_output_directory="qa/certs"
certificate_filename="localhost.crt"
key_filename="localhost.key"
default_days="825"
apple_max_days="825"
key_algorithm="ec"
key_curve="prime256v1"
subject_alt_names="DNS:localhost,IP:127.0.0.1"
extended_key_usage="serverAuth"
key_usage="critical,digitalSignature,keyCertSign"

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

# The key is a private key for a certificate whose only purpose is a local
# QA loop, but a leaked private key is a leaked private key. Keep it
# unreadable to other accounts on this machine regardless of the caller's
# umask, then pin the mode explicitly so a permissive umask can't weaken it.
umask 077

openssl req -x509 \
    -newkey "$key_algorithm" -pkeyopt "ec_paramgen_curve:${key_curve}" -nodes \
    -sha256 -days "$days" \
    -subj "/CN=localhost" \
    -addext "subjectAltName=${subject_alt_names}" \
    -addext "extendedKeyUsage=${extended_key_usage}" \
    -addext "keyUsage=${key_usage}" \
    -keyout "$key" -out "$certificate"

chmod 600 "$key"
chmod 644 "$certificate"

echo "Certificate: $certificate"
echo "Key:         $key"
echo "Reminder: tell the iOS Simulator to trust this certificate again — a previous trust decision does not carry over to a regenerated file."
