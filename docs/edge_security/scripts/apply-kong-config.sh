#!/usr/bin/env bash
# Valida kong/kong.yml y lo carga en el Kong en ejecución con POST /config,
# sin reiniciar. La Admin API escucha solo en el loopback del contenedor, así
# que curl corre en un contenedor que comparte su red.
# Uso (desde docs/edge_security): scripts/apply-kong-config.sh
set -euo pipefail

kong_image="kong:3.9.5"
kong_container="$(docker compose ps -q kong)"

docker run --rm -v "$PWD/kong:/kong:ro" "$kong_image" kong config parse /kong/kong.yml

docker run --rm --network "container:$kong_container" -v "$PWD/kong:/kong:ro" \
  curlimages/curl:8.24.0 -fsS -X POST http://127.0.0.1:8001/config \
  -F config=@/kong/kong.yml -o /dev/null
echo "kong.yml cargado."
