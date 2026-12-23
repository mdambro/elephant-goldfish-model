#!/usr/bin/env bash
# Imprime el bloque `jwt_secrets` de kong.yml a partir del JWKS de Keycloak:
# una entrada por clave de firma RS256 (activa o pasiva), con su kid.
# Uso: scripts/jwks-to-kong.sh https://auth.example.com/realms/app
# Requiere curl, jq y openssl.
set -euo pipefail

realm_url="${1:?Uso: $0 <URL del realm>}"
jwks="$(curl -fsS "${realm_url%/}/protocol/openid-connect/certs")"

echo "    jwt_secrets:"
jq -r '.keys[] | select(.use == "sig" and .alg == "RS256") | [.kid, .x5c[0]] | @tsv' <<<"$jwks" |
  while IFS=$'\t' read -r kid x5c; do
    pem="$(printf -- '-----BEGIN CERTIFICATE-----\n%s\n-----END CERTIFICATE-----\n' \
      "$(fold -w 64 <<<"$x5c")" | openssl x509 -pubkey -noout)"
    echo "      - key: \"$kid\""
    echo "        algorithm: RS256"
    echo "        rsa_public_key: |"
    sed 's/^/          /' <<<"$pem"
  done
