#!/usr/bin/env bash
# Compila Mesa dentro de un contenedor Debian 13 (trixie) usando el empaquetado
# oficial de Debian (trixie-backports) como base y añadiendo los flags de LudusOS.
#
# Entorno esperado:
#   MESA_VERSION   versión del paquete fuente Debian (p.ej. 26.1.6-1~bpo13+1)
#   MESA_ARCH      amd64 | i386 (por defecto: arquitectura del contenedor)
#   LUDUS_SUFFIX   sufijo de versión (por defecto: ludusv3)
#   JOBS           paralelismo de compilación (por defecto: nproc)
#   REPO_DIR       ruta del repo montado (por defecto: /repo)
#   OUT_DIR        directorio de salida para los .deb (por defecto: /out)
#   HOST_UID/GID   opcional: propietario final de OUT_DIR
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive
export LC_ALL=C

MESA_VERSION="${MESA_VERSION:?MESA_VERSION no está definida}"
MESA_ARCH="${MESA_ARCH:-$(dpkg --print-architecture)}"
LUDUS_SUFFIX="${LUDUS_SUFFIX:-ludusv3}"
JOBS="${JOBS:-$(nproc)}"
REPO_DIR="${REPO_DIR:-/repo}"
OUT_DIR="${OUT_DIR:-/out}"
HOST_UID="${HOST_UID:-}"
HOST_GID="${HOST_GID:-}"
MIRROR="${DEBIAN_MIRROR:-http://deb.debian.org/debian}"
POOL_URL="${DEBIAN_POOL_URL:-https://deb.debian.org/debian/pool/main/m/mesa}"

TARGET_ARCH="$(dpkg --print-architecture)"
if [ "$MESA_ARCH" != "$TARGET_ARCH" ]; then
  echo "ERROR: MESA_ARCH=$MESA_ARCH no coincide con la arquitectura del contenedor ($TARGET_ARCH)" >&2
  exit 1
fi

case "$MESA_ARCH" in
  amd64|i386) ;;
  *)
    echo "ERROR: arquitectura no soportada: $MESA_ARCH" >&2
    exit 1
    ;;
esac

if [ ! -r /etc/os-release ]; then
  echo "ERROR: no se puede leer /etc/os-release" >&2
  exit 1
fi
# shellcheck disable=SC1091
. /etc/os-release
if [ "${ID:-}" != "debian" ] || [ "${VERSION_CODENAME:-}" != "trixie" ]; then
  echo "ERROR: este script debe ejecutarse en Debian 13 (trixie); detectado: ${PRETTY_NAME:-desconocido}" >&2
  exit 1
fi

if ! [[ "$MESA_VERSION" =~ ^[0-9][A-Za-z0-9.+~-]*$ ]]; then
  echo "ERROR: versión Debian inválida: $MESA_VERSION" >&2
  exit 1
fi
if ! [[ "$LUDUS_SUFFIX" =~ ^[A-Za-z0-9][A-Za-z0-9.+~-]*$ ]]; then
  echo "ERROR: sufijo de versión inválido: $LUDUS_SUFFIX" >&2
  exit 1
fi

cleanup() {
  if [ -n "$HOST_UID" ] && [ -n "$HOST_GID" ] && [ -d "$OUT_DIR" ]; then
    chown -R "${HOST_UID}:${HOST_GID}" "$OUT_DIR" 2>/dev/null || true
  fi
}
trap cleanup EXIT

echo "=== Ludus-Mesa build ==="
echo "Arquitectura:  $MESA_ARCH"
echo "Versión base:  $MESA_VERSION"
echo "Sufijo Ludus:  +$LUDUS_SUFFIX"
echo "Jobs:          $JOBS"
echo "Fecha:         $(date -u +%Y-%m-%dT%H:%M:%SZ)"

# Habilitar trixie-backports (necesario para build-deps como directx-headers-dev).
cat > /etc/apt/sources.list.d/trixie-backports.sources <<EOF
Types: deb
URIs: ${MIRROR}
Suites: trixie-backports
Components: main
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF

echo "=== Actualizando apt e instalando herramientas de build ==="
apt-get update
apt-get install -y --no-install-recommends \
  ca-certificates \
  curl \
  dpkg-dev \
  build-essential \
  debhelper \
  devscripts \
  equivs \
  fakeroot \
  xz-utils \
  python3

# Leer flags de la configuración del repo.
FLAGS_FILE="${REPO_DIR}/configs/flags/${MESA_ARCH}.flags"
if [ ! -f "$FLAGS_FILE" ]; then
  echo "ERROR: no existe $FLAGS_FILE" >&2
  exit 1
fi

CFLAGS_EXTRA="$(sed 's/#.*//' "$FLAGS_FILE" | tr '\n' ' ' | tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//')"
if [ -z "$CFLAGS_EXTRA" ]; then
  echo "ERROR: $FLAGS_FILE no contiene flags" >&2
  exit 1
fi
echo "Flags extra:   $CFLAGS_EXTRA"

WORK_DIR=/build
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR/source" "$WORK_DIR/work" "$OUT_DIR"

DSC="mesa_${MESA_VERSION}.dsc"
echo "=== Descargando fuente Debian: $DSC ==="
curl -fsSL --retry 3 --retry-delay 2 -o "$WORK_DIR/source/$DSC" "$POOL_URL/$DSC"

mapfile -t SOURCE_FILES < <(awk '
  /^Files:/ { in_files = 1; next }
  in_files && /^[[:space:]]+[0-9a-fA-F]+[[:space:]]+[0-9]+[[:space:]]+/ {
    print $3
    next
  }
  in_files { in_files = 0 }
' "$WORK_DIR/source/$DSC")

if [ "${#SOURCE_FILES[@]}" -eq 0 ]; then
  echo "ERROR: no se encontraron ficheros en la sección Files: de $DSC" >&2
  exit 1
fi

for file in "${SOURCE_FILES[@]}"; do
  case "$file" in
    */*|*\\*|.|..)
      echo "ERROR: nombre de fichero sospechoso en .dsc: $file" >&2
      exit 1
      ;;
  esac
  echo "Descargando $file"
  curl -fsSL --retry 3 --retry-delay 2 -o "$WORK_DIR/source/$file" "$POOL_URL/$file"
done

cd "$WORK_DIR/work"
echo "=== Extrayendo fuente ==="
dpkg-source -x "$WORK_DIR/source/$DSC"

SRC_DIR="$(find "$WORK_DIR/work" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
if [ -z "$SRC_DIR" ] || [ ! -d "$SRC_DIR/debian" ]; then
  echo "ERROR: no se pudo extraer el árbol fuente de Mesa" >&2
  exit 1
fi
echo "Fuente extraída en: $SRC_DIR"

echo "=== Aplicando overlay LudusOS ==="
CFLAGS_EXTRA="$CFLAGS_EXTRA" \
MESA_ARCH="$MESA_ARCH" \
LUDUS_SUFFIX="$LUDUS_SUFFIX" \
  bash "$REPO_DIR/scripts/apply-overlay.sh" "$SRC_DIR"

NEW_VERSION="$(cd "$SRC_DIR" && dpkg-parsechangelog -S Version)"
EXPECTED_VERSION="${MESA_VERSION}+${LUDUS_SUFFIX}"
if [ "$NEW_VERSION" != "$EXPECTED_VERSION" ]; then
  echo "ERROR: versión resultante $NEW_VERSION != esperada $EXPECTED_VERSION" >&2
  exit 1
fi
echo "Versión a construir: $NEW_VERSION"

echo "=== Instalando build-dependencies ==="
cd "$SRC_DIR"
if ! mk-build-deps --install --remove \
  --tool "apt-get -y --no-install-recommends" \
  debian/control; then
  echo "Reintentando build-dependencies con trixie-backports como target..."
  rm -rf "$SRC_DIR"/mesa-build-deps* "$SRC_DIR"/*-build-deps*.deb 2>/dev/null || true
  mk-build-deps --install --remove \
    --tool "apt-get -y --no-install-recommends -t trixie-backports" \
    debian/control
fi
# Por si mk-build-deps deja artefactos en el árbol fuente.
rm -rf "$SRC_DIR"/mesa-build-deps* "$SRC_DIR"/*-build-deps*.deb 2>/dev/null || true

echo "=== Verificando flags efectivos ==="
EFFECTIVE_CFLAGS="$(DEB_CFLAGS_APPEND="$CFLAGS_EXTRA" DEB_CXXFLAGS_APPEND="$CFLAGS_EXTRA" dpkg-buildflags --get CFLAGS)"
echo "CFLAGS resultantes: $EFFECTIVE_CFLAGS"
for token in $CFLAGS_EXTRA; do
  case " $EFFECTIVE_CFLAGS " in
    *" $token "*) ;;
    *)
      echo "ERROR: el flag '$token' no aparece en CFLAGS de dpkg-buildflags" >&2
      exit 1
      ;;
  esac
done

echo "=== Compilando Mesa ($NEW_VERSION, $MESA_ARCH) ==="
DEB_CFLAGS_APPEND="$CFLAGS_EXTRA" \
DEB_CXXFLAGS_APPEND="$CFLAGS_EXTRA" \
DEB_BUILD_OPTIONS="parallel=${JOBS} noautodbgsym" \
  dpkg-buildpackage -b -us -uc -j"$JOBS"

echo "=== Recolectando paquetes ==="
shopt -s nullglob
DEBS=("$WORK_DIR/work"/*.deb)
if [ "${#DEBS[@]}" -eq 0 ]; then
  echo "ERROR: dpkg-buildpackage no generó ningún .deb" >&2
  exit 1
fi

count=0
for deb in "${DEBS[@]}"; do
  base="$(basename "$deb")"
  case "$base" in
    *-dbgsym_*|*-dbg_*)
      echo "Ignorando paquete de debug: $base"
      continue
      ;;
  esac

  pkg_arch="$(dpkg-deb -f "$deb" Architecture)"
  pkg_version="$(dpkg-deb -f "$deb" Version)"

  if [ "$pkg_version" != "$NEW_VERSION" ]; then
    echo "ERROR: $base tiene versión $pkg_version, se esperaba $NEW_VERSION" >&2
    exit 1
  fi
  if [ "$pkg_arch" != "$MESA_ARCH" ] && [ "$pkg_arch" != "all" ]; then
    echo "ERROR: $base tiene arquitectura $pkg_arch, se esperaba $MESA_ARCH" >&2
    exit 1
  fi

  cp -v "$deb" "$OUT_DIR/"
  count=$((count + 1))
done

if [ "$count" -eq 0 ]; then
  echo "ERROR: no se recolectó ningún paquete" >&2
  exit 1
fi

echo "=== Build completado: $count paquetes en $OUT_DIR ==="
ls -lh "$OUT_DIR"
