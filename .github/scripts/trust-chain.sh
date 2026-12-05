#!/bin/sh
# Copied from dgarnier/mdsplus-rs docker/mdsip-test/trust-chain.sh.
#
# Some hosts (www.mdsplus.org among them) send only their leaf certificate.
# macOS fetches the missing intermediates itself; OpenSSL on Linux does not,
# so curl (and brew audit --online) fails with "unable to get local issuer
# certificate". This follows the AIA "CA Issuers" URLs to fetch the chain and
# adds the intermediates to the system trust store. Run as root.
#
# trust-chain.sh <host>
#
# Trust the intermediates <host>'s certificate needs, for a host that serves its
# leaf alone. Each issuer is fetched from the AIA "CA Issuers" URL of the
# certificate it signed, until the leaf verifies for <host> against a root the
# system already trusts; only then is that path installed. Nothing fetched is
# trusted unless it is on that verified path.
set -eu
host=$1
roots=/etc/ssl/certs/ca-certificates.crt
work=$(mktemp -d)
cd "$work"

# Bounded and retried: an unreachable host otherwise blocks for the kernel's ~2 minute
# connect timeout and then fails with only "Could not read certificate".
tries=0
until echo | timeout 20 openssl s_client -connect "$host:443" -servername "$host" 2>err.txt \
    | openssl x509 -out leaf.pem 2>/dev/null; do
    tries=$((tries + 1))
    if [ "$tries" -ge 3 ]; then
        echo "trust-chain: no certificate from $host:443 after $tries tries:" >&2
        cat err.txt >&2
        exit 1
    fi
    sleep 5
done
: >chain.pem
cert=leaf.pem
step=0
until openssl verify -CAfile "$roots" -untrusted chain.pem -verify_hostname "$host" leaf.pem \
    >/dev/null 2>&1; do
    step=$((step + 1))
    if [ "$step" -gt 4 ]; then
        echo "trust-chain: $host does not verify within 4 certificates" >&2
        exit 1
    fi
    aia=$(openssl x509 -in "$cert" -noout -ext authorityInfoAccess \
        | sed -n 's/.*CA Issuers - URI://p' | head -1)
    if [ -z "$aia" ]; then
        echo "trust-chain: $cert names no issuer to fetch" >&2
        exit 1
    fi
    curl -fsSL "https:${aia#http:}" -o fetched || curl -fsSL "$aia" -o fetched
    openssl x509 -inform DER -in fetched -out "$step.all" 2>/dev/null \
        || openssl pkcs7 -inform DER -in fetched -print_certs -out "$step.all"
    # A bundle may hold several; keep the one that issued $cert.
    want=$(openssl x509 -in "$cert" -noout -issuer_hash)
    awk -v p="$step.part." '/BEGIN CERTIFICATE/ { n++ } n { print > (p n) }' "$step.all"
    found=
    for part in "$step".part.*; do
        if [ "$(openssl x509 -in "$part" -noout -subject_hash)" = "$want" ]; then
            found=$part
            break
        fi
    done
    if [ -z "$found" ]; then
        echo "trust-chain: nothing fetched from $aia issued $cert" >&2
        exit 1
    fi
    cp "$found" "$step.pem"
    cat "$step.pem" >>chain.pem
    cert=$step.pem
done

n=1
while [ -e "$n.pem" ]; do
    cp "$n.pem" "/usr/local/share/ca-certificates/$host-$n.crt"
    n=$((n + 1))
done
update-ca-certificates
cd /
rm -rf "$work"
