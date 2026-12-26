#!/usr/bin/env bash
# Aplica el overlay de LudusOS sobre una fuente Debian de Mesa ya extraída.
#
# Solo modifica debian/changelog para:
#   - añadir el sufijo de versión de Ludus (por defecto +ludusv3)
#   - dejar constancia de la arquitectura y los flags usados
#
# Los flags de compilación se inyectan vía DEB_CFLAGS_APPEND /
# DEB_CXXFLAGS_APPEND (ver scripts/build-in-container.sh).
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "Uso: $0 <directorio-fuente-mesa>" >&2
  exit 2
fi

SRC_DIR=$1
SUFFIX=${LUDUS_SUFFIX:-ludusv3}
ARCH=${MESA_ARCH:-unknown}
CFLAGS_EXTRA=${CFLAGS_EXTRA:-}
MAINTAINER=${LUDUS_MAINTAINER:-LudusOS <ludus@localhost>}

if [ ! -d "$SRC_DIR/debian" ]; then
  echo "ERROR: no existe $SRC_DIR/debian" >&2
  exit 1
fi

if ! [[ "$SUFFIX" =~ ^[A-Za-z0-9][A-Za-z0-9.+~-]*$ ]]; then
  echo "ERROR: sufijo de versión inválido: $SUFFIX" >&2
  exit 1
fi

cd "$SRC_DIR"

SOURCE_NAME="$(dpkg-parsechangelog -S Source)"
OLD_VERSION="$(dpkg-parsechangelog -S Version)"
DISTRIBUTION="$(dpkg-parsechangelog -S Distribution)"

case "$OLD_VERSION" in
  *"+${SUFFIX}")
    echo "ERROR: la versión $OLD_VERSION ya tiene el sufijo +${SUFFIX}" >&2
    exit 1
    ;;
esac

NEW_VERSION="${OLD_VERSION}+${SUFFIX}"
if [ -n "${SOURCE_DATE_EPOCH:-}" ]; then
  if ! [[ "$SOURCE_DATE_EPOCH" =~ ^[0-9]+$ ]]; then
    echo "ERROR: SOURCE_DATE_EPOCH inválido: $SOURCE_DATE_EPOCH" >&2
    exit 1
  fi
  BUILD_DATE="$(LC_ALL=C date -R -d "@${SOURCE_DATE_EPOCH}")"
else
  BUILD_DATE="$(LC_ALL=C date -R)"
fi

TMP_CHANGELOG="$(mktemp)"
trap 'rm -f "$TMP_CHANGELOG"' EXIT

{
  printf '%s (%s) %s; urgency=medium\n' "$SOURCE_NAME" "$NEW_VERSION" "$DISTRIBUTION"
  printf '\n'
  printf '  * LudusOS rebuild for x86-64-v3 (%s).\n' "$ARCH"
  printf '    Flags appended to CFLAGS/CXXFLAGS: %s\n' "${CFLAGS_EXTRA:-<none>}"
  printf '    Based on Debian source version %s.\n' "$OLD_VERSION"
  printf '\n'
  printf ' -- %s  %s\n' "$MAINTAINER" "$BUILD_DATE"
  printf '\n'
  cat debian/changelog
} > "$TMP_CHANGELOG"

cat "$TMP_CHANGELOG" > debian/changelog

echo "Overlay aplicado: nueva versión Debian = $NEW_VERSION"
