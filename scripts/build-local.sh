#!/usr/bin/env bash
# Construye Mesa localmente usando Docker, sin instalar nada en el host.
#
# Uso:
#   ./scripts/build-local.sh [--version 26.3.3-1] [--arch both|amd64|i386]
#                            [--suffix ludusv3] [--output dist] [--jobs N]
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION=""
ARCHITECTURES="both"
SUFFIX="ludusv3"
OUTPUT_DIR="$REPO_ROOT/dist"
JOBS="$(nproc)"

usage() {
  cat <<'EOF'
Uso: ./scripts/build-local.sh [opciones]

Opciones:
  --version <ver>    Versión del paquete fuente Debian (por defecto: .state/mesa_version.txt)
  --arch <arch>      both | amd64 | i386 (por defecto: both)
  --suffix <sufijo>  Sufijo de versión de Ludus (por defecto: ludusv3)
  --output <dir>     Directorio de salida (por defecto: ./dist)
  --jobs <n>         Paralelismo dentro del contenedor (por defecto: nproc)
  -h, --help         Muestra esta ayuda

Requiere Docker y ejecuta contenedores Debian 13 (amd64/i386). No instala
paquetes ni modifica el host; los .deb resultantes se escriben en --output.
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --version)
      VERSION="${2:?falta valor para --version}"
      shift 2
      ;;
    --version=*)
      VERSION="${1#*=}"
      shift
      ;;
    --arch|--architectures)
      ARCHITECTURES="${2:?falta valor para --arch}"
      shift 2
      ;;
    --arch=*|--architectures=*)
      ARCHITECTURES="${1#*=}"
      shift
      ;;
    --suffix)
      SUFFIX="${2:?falta valor para --suffix}"
      shift 2
      ;;
    --suffix=*)
      SUFFIX="${1#*=}"
      shift
      ;;
    --output|-o)
      OUTPUT_DIR="${2:?falta valor para --output}"
      shift 2
      ;;
    --output=*)
      OUTPUT_DIR="${1#*=}"
      shift
      ;;
    --jobs|-j)
      JOBS="${2:?falta valor para --jobs}"
      shift 2
      ;;
    --jobs=*)
      JOBS="${1#*=}"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: opción desconocida: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ -z "$VERSION" ]; then
  VERSION="$(tr -d '[:space:]' < "$REPO_ROOT/.state/mesa_version.txt")"
fi
SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(date +%s)}"

if ! [[ "$VERSION" =~ ^[0-9][A-Za-z0-9.+~-]*$ ]]; then
  echo "ERROR: versión Debian inválida: $VERSION" >&2
  exit 1
fi
if ! [[ "$SUFFIX" =~ ^[A-Za-z0-9][A-Za-z0-9.+~-]*$ ]]; then
  echo "ERROR: sufijo inválido: $SUFFIX" >&2
  exit 1
fi
if ! [[ "$JOBS" =~ ^[1-9][0-9]*$ ]]; then
  echo "ERROR: --jobs debe ser un entero positivo" >&2
  exit 1
fi

case "$ARCHITECTURES" in
  both) ARCH_LIST=(amd64 i386) ;;
  amd64|i386) ARCH_LIST=("$ARCHITECTURES") ;;
  *)
    echo "ERROR: --arch inválido: $ARCHITECTURES (usa both|amd64|i386)" >&2
    exit 1
    ;;
esac

if ! command -v docker >/dev/null 2>&1; then
  echo "ERROR: Docker no está instalado o no está en PATH." >&2
  echo "Este script usa contenedores para no instalar nada en el host." >&2
  exit 1
fi

mkdir -p "$OUTPUT_DIR/logs"
ABS_OUTPUT="$(cd "$OUTPUT_DIR" && pwd)"

echo "=== Ludus-Mesa local build ==="
echo "Versión base: $VERSION"
echo "Sufijo:       +$SUFFIX"
echo "Arquitecturas: ${ARCH_LIST[*]}"
echo "Salida:       $ABS_OUTPUT"
echo "SOURCE_DATE_EPOCH: $SOURCE_DATE_EPOCH"

for arch in "${ARCH_LIST[@]}"; do
  mkdir -p "$ABS_OUTPUT/$arch"
  echo
  echo "=== Compilando $arch (debian:13, linux/$arch) ==="
  set -o pipefail
  docker run --rm \
    --platform "linux/${arch}" \
    -v "$REPO_ROOT:/repo:ro" \
    -v "$ABS_OUTPUT/$arch:/out" \
    -e "MESA_VERSION=$VERSION" \
    -e "MESA_ARCH=$arch" \
    -e "LUDUS_SUFFIX=$SUFFIX" \
    -e "JOBS=$JOBS" \
    -e "SOURCE_DATE_EPOCH=$SOURCE_DATE_EPOCH" \
    -e "HOST_UID=$(id -u)" \
    -e "HOST_GID=$(id -g)" \
    debian:13 \
    bash /repo/scripts/build-in-container.sh \
    2>&1 | tee "$ABS_OUTPUT/logs/build-${arch}.log"
done

echo
echo "=== Paquetes generados ==="
find "$ABS_OUTPUT" -maxdepth 2 -type f -name '*.deb' -printf '%p\n' | sort
