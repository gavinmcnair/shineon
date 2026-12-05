#!/bin/sh
# Creates a self-signed code-signing identity in the login keychain, so that macOS
# keeps the app's Bluetooth permission across rebuilds. To remove it:
#   security delete-identity -c "shineon local signing"
set -eu
name="shineon local signing"
if security find-identity -p codesigning | grep -q "$name"; then
    echo "\"$name\" already exists"
    exit 0
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
umask 077
cat > "$tmp/cert.conf" <<CONF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -config "$tmp/cert.conf" -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null
password=$(/usr/bin/openssl rand -hex 16)
/usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
    -name "$name" -passout "pass:$password" -out "$tmp/identity.p12"
security import "$tmp/identity.p12" -P "$password" -T /usr/bin/codesign \
    -k "$HOME/Library/Keychains/login.keychain-db"
echo "Created \"$name\""
