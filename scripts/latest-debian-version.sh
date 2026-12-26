#!/usr/bin/env bash
# Obtiene la última versión del paquete fuente mesa en una suite de Debian.
# Por defecto: sid (unstable), donde se publica la versión más reciente.
# Salida: una línea con la versión Debian (la mayor según dpkg).
set -euo pipefail

MIRROR="${DEBIAN_MIRROR:-https://deb.debian.org/debian}"
SUITE="${DEBIAN_SUITE:-sid}"
SOURCES_FILE="$(mktemp)"
VERSIONS_FILE="$(mktemp)"
trap 'rm -f "$SOURCES_FILE" "$VERSIONS_FILE"' EXIT

curl -fsSL --retry 3 --retry-delay 2 \
  "$MIRROR/dists/$SUITE/main/source/Sources.xz" \
  | xz -dc > "$SOURCES_FILE"

python3 - "$SOURCES_FILE" > "$VERSIONS_FILE" <<'PY'
import sys

text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
versions = set()

for para in text.split("\n\n"):
    pkg = None
    ver = None
    for line in para.splitlines():
        if line.startswith("Package: "):
            pkg = line.split(":", 1)[1].strip()
        elif line.startswith("Version: "):
            ver = line.split(":", 1)[1].strip()
    if pkg == "mesa" and ver:
        versions.add(ver)

for v in sorted(versions):
    print(v)
PY

latest=""
while IFS= read -r v; do
  [ -n "$v" ] || continue
  if [ -z "$latest" ] || dpkg --compare-versions "$v" gt "$latest"; then
    latest="$v"
  fi
done < "$VERSIONS_FILE"

if [ -z "$latest" ]; then
  echo "ERROR: no se encontró mesa en $SUITE" >&2
  exit 1
fi

printf '%s\n' "$latest"
