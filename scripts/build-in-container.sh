#!/usr/bin/env bash
# Compila Mesa (última versión empaquetada en Debian unstable) dentro de un
# contenedor Debian 13 (trixie), adaptando las dependencias necesarias sin
# desactivar drivers ni features, y añadiendo los flags x86-64-v3 de LudusOS.
#
# Entorno esperado:
#   MESA_VERSION   versión del paquete fuente Debian (p.ej. 26.3.3-1)
#   MESA_ARCH      amd64 | i386 (por defecto: arquitectura del contenedor)
#   LUDUS_SUFFIX   sufijo de versión (por defecto: ludusv3)
#   JOBS           paralelismo de compilación (por defecto: nproc)
#   REPO_DIR       ruta del repo montado (por defecto: /repo)
#   OUT_DIR        directorio de salida para los .deb (por defecto: /out)
#   HOST_UID/GID   opcional: propietario final de OUT_DIR
#   SOURCE_DATE_EPOCH opcional: build reproducible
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
POOL_BASE="${DEBIAN_POOL_BASE:-https://deb.debian.org/debian}"
POOL_URL="${DEBIAN_POOL_URL:-${POOL_BASE}/pool/main/m/mesa}"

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

# Versiones de las dependencias que se reconstruyen para trixie.
# shellcheck disable=SC1091
. "${REPO_DIR}/configs/trixie-helpers.env"

cleanup() {
  if [ -n "$HOST_UID" ] && [ -n "$HOST_GID" ] && [ -d "$OUT_DIR" ]; then
    chown -R "${HOST_UID}:${HOST_GID}" "$OUT_DIR" 2>/dev/null || true
  fi
}
trap cleanup EXIT

echo "=== Ludus-Mesa build (upstream reciente sobre Debian 13) ==="
echo "Arquitectura:  $MESA_ARCH"
echo "Versión Mesa:  $MESA_VERSION"
echo "Sufijo Ludus:  +$LUDUS_SUFFIX"
echo "Jobs:          $JOBS"
echo "Fecha:         $(date -u +%Y-%m-%dT%H:%M:%SZ)"
[ -n "${SOURCE_DATE_EPOCH:-}" ] && echo "SOURCE_DATE_EPOCH: $SOURCE_DATE_EPOCH"

# Habilitar trixie-backports (directx-headers-dev >= 1.619.1).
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

# directx-headers-dev >= 1.619.1 solo está en trixie-backports.
apt-get install -y --no-install-recommends -t trixie-backports \
  directx-headers-dev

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

export MESA_ARCH LUDUS_SUFFIX CFLAGS_EXTRA
if [ -n "${SOURCE_DATE_EPOCH:-}" ]; then
  export SOURCE_DATE_EPOCH
fi

WORK_DIR=/build
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR/helpers" "$WORK_DIR/mesa" "$OUT_DIR"

# ---------------------------------------------------------------------------
# Funciones auxiliares
# ---------------------------------------------------------------------------

fetch_debian_source() {
  local source_name=$1
  local source_version=$2
  local pool_dir=$3
  local dest=$4
  local base="${POOL_BASE}/${pool_dir}"
  local dsc="${source_name}_${source_version}.dsc"
  local files=()
  local file

  echo ">>> Descargando fuente Debian: ${source_name} ${source_version}" >&2
  rm -rf "$dest"
  mkdir -p "$dest"

  curl -fsSL --retry 3 --retry-delay 2 -o "$dest/$dsc" "$base/$dsc"

  mapfile -t files < <(awk '
    /^Files:/ { in_files = 1; next }
    in_files && /^[[:space:]]+[0-9a-fA-F]+[[:space:]]+[0-9]+[[:space:]]+/ {
      print $3
      next
    }
    in_files { in_files = 0 }
  ' "$dest/$dsc")

  if [ "${#files[@]}" -eq 0 ]; then
    echo "ERROR: no se encontraron ficheros en la sección Files: de $dsc" >&2
    exit 1
  fi

  for file in "${files[@]}"; do
    case "$file" in
      */*|*\\*|.|..)
        echo "ERROR: nombre de fichero sospechoso en .dsc: $file" >&2
        exit 1
        ;;
    esac
    curl -fsSL --retry 3 --retry-delay 2 -o "$dest/$file" "$base/$file"
  done

  (cd "$dest" && dpkg-source -x "$dest/$dsc" >/dev/null)

  local src_dir
  src_dir="$(find "$dest" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
  if [ -z "$src_dir" ] || [ ! -d "$src_dir/debian" ]; then
    echo "ERROR: no se pudo extraer el árbol fuente de ${source_name}" >&2
    exit 1
  fi
  printf '%s\n' "$src_dir"
}

apply_overlay_to() {
  local src_dir=$1
  echo ">>> Aplicando overlay LudusOS (+${LUDUS_SUFFIX})"
  bash "${REPO_DIR}/scripts/apply-overlay.sh" "$src_dir"
}

install_build_deps() {
  local src_dir=$1
  echo ">>> Instalando build-dependencies de $(basename "$src_dir")"
  (
    cd "$src_dir"
    mk-build-deps --install --remove \
      --tool "apt-get -y --no-install-recommends" \
      debian/control
  )
  # Por si mk-build-deps deja artefactos en el árbol fuente.
  rm -f "$src_dir"/*-build-deps*.deb 2>/dev/null || true
}

build_debian_source() {
  local src_dir=$1
  local build_flag="${2:--b}"
  echo ">>> Compilando $(basename "$src_dir") ($build_flag)"
  (
    cd "$src_dir"
    DEB_CFLAGS_APPEND="$CFLAGS_EXTRA" \
    DEB_CXXFLAGS_APPEND="$CFLAGS_EXTRA" \
    DEB_BUILD_OPTIONS="parallel=${JOBS} noautodbgsym" \
      dpkg-buildpackage "$build_flag" -us -uc -j"$JOBS"
  )
}

install_generated_debs() {
  local build_parent=$1
  local debs=()
  mapfile -t debs < <(find "$build_parent" -maxdepth 1 -type f -name '*.deb' \
    ! -name '*-dbgsym_*' ! -name '*-dbg_*' | sort |
    grep -Ev '/(libdrm-tests|.*-build-deps)_' || true)
  if [ "${#debs[@]}" -eq 0 ]; then
    echo "ERROR: no hay .deb generados en $build_parent" >&2
    exit 1
  fi
  apt-get install -y --no-install-recommends "${debs[@]}"
}

copy_wayland_runtime_debs() {
  local build_parent=$1
  local debs=()
  local deb pkg copied=0
  mapfile -t debs < <(find "$build_parent" -maxdepth 1 -type f -name 'libwayland-*.deb' \
    ! -name '*-dbgsym_*' ! -name '*-dbg_*' | sort)
  for deb in "${debs[@]}"; do
    pkg="$(dpkg-deb -f "$deb" Package)"
    case "$pkg" in
      libwayland-dev|libwayland-bin|libwayland-doc|libwayland-egl-backend-dev) continue ;;
    esac
    cp -v "$deb" "$OUT_DIR/"
    copied=$((copied + 1))
  done
  if [ "$copied" -eq 0 ]; then
    echo "ERROR: no se copiaron paquetes runtime de libwayland" >&2
    exit 1
  fi
}

copy_display_info_runtime_debs() {
  local build_parent=$1
  local debs=()
  local deb pkg copied=0
  mapfile -t debs < <(find "$build_parent" -maxdepth 1 -type f -name 'libdisplay-info*.deb' \
    ! -name '*-dbgsym_*' ! -name '*-dbg_*' | sort)
  for deb in "${debs[@]}"; do
    pkg="$(dpkg-deb -f "$deb" Package)"
    case "$pkg" in
      libdisplay-info-dev|libdisplay-info-bin) continue ;;
    esac
    cp -v "$deb" "$OUT_DIR/"
    copied=$((copied + 1))
  done
  if [ "$copied" -eq 0 ]; then
    echo "ERROR: no se copiaron paquetes runtime de libdisplay-info" >&2
    exit 1
  fi
}

copy_libdrm_runtime_debs() {
  local build_parent=$1
  local debs=()
  local deb pkg copied=0
  mapfile -t debs < <(find "$build_parent" -maxdepth 1 -type f -name 'libdrm*.deb' \
    ! -name '*-dbgsym_*' ! -name '*-dbg_*' | sort)
  for deb in "${debs[@]}"; do
    pkg="$(dpkg-deb -f "$deb" Package)"
    case "$pkg" in
      libdrm-dev|libdrm-tests) continue ;;
    esac
    cp -v "$deb" "$OUT_DIR/"
    copied=$((copied + 1))
  done
  if [ "$copied" -eq 0 ]; then
    echo "ERROR: no se copiaron paquetes runtime de libdrm" >&2
    exit 1
  fi
}

copy_translator_runtime_debs() {
  local build_parent=$1
  local debs=()
  local deb pkg copied=0
  mapfile -t debs < <(find "$build_parent" -maxdepth 1 -type f -name '*.deb' \
    ! -name '*-dbgsym_*' ! -name '*-dbg_*' | sort)
  for deb in "${debs[@]}"; do
    pkg="$(dpkg-deb -f "$deb" Package)"
    case "$pkg" in
      libllvmspirvlib[0-9]*) ;;
      *) continue ;;
    esac
    cp -v "$deb" "$OUT_DIR/"
    copied=$((copied + 1))
  done
  if [ "$copied" -eq 0 ]; then
    echo "ERROR: no se copió la librería runtime de spirv-llvm-translator" >&2
    exit 1
  fi
}

# ---------------------------------------------------------------------------
# Dependencias backporteadas para trixie (todas sin desactivar nada)
# ---------------------------------------------------------------------------

echo
echo "=== [1/8] wayland ${WAYLAND_VERSION} (runtime >= 1.24 para Mesa) ==="
HELPER_DIR="${WORK_DIR}/helpers/wayland"
SRC_DIR="$(fetch_debian_source "wayland" "$WAYLAND_VERSION" "pool/main/w/wayland" "$HELPER_DIR")"
apply_overlay_to "$SRC_DIR"
install_build_deps "$SRC_DIR"
build_debian_source "$SRC_DIR" "-B"
install_generated_debs "$HELPER_DIR"
copy_wayland_runtime_debs "$HELPER_DIR"

echo
echo "=== [2/8] libdisplay-info ${LIBDISPLAY_INFO_VERSION} (runtime >= 0.3.0) ==="
HELPER_DIR="${WORK_DIR}/helpers/libdisplay-info"
SRC_DIR="$(fetch_debian_source "libdisplay-info" "$LIBDISPLAY_INFO_VERSION" "pool/main/libd/libdisplay-info" "$HELPER_DIR")"
apply_overlay_to "$SRC_DIR"
install_build_deps "$SRC_DIR"
build_debian_source "$SRC_DIR"
install_generated_debs "$HELPER_DIR"
copy_display_info_runtime_debs "$HELPER_DIR"

echo
echo "=== [3/8] wayland-protocols ${WAYLAND_PROTOCOLS_VERSION} ==="
HELPER_DIR="${WORK_DIR}/helpers/wayland-protocols"
SRC_DIR="$(fetch_debian_source "wayland-protocols" "$WAYLAND_PROTOCOLS_VERSION" "pool/main/w/wayland-protocols" "$HELPER_DIR")"
apply_overlay_to "$SRC_DIR"
install_build_deps "$SRC_DIR"
build_debian_source "$SRC_DIR"
install_generated_debs "$HELPER_DIR"

echo
echo "=== [4/8] spirv-headers ${SPIRV_HEADERS_VERSION} ==="
HELPER_DIR="${WORK_DIR}/helpers/spirv-headers"
SRC_DIR="$(fetch_debian_source "spirv-headers" "$SPIRV_HEADERS_VERSION" "pool/main/s/spirv-headers" "$HELPER_DIR")"
apply_overlay_to "$SRC_DIR"
install_build_deps "$SRC_DIR"
build_debian_source "$SRC_DIR"
install_generated_debs "$HELPER_DIR"

echo
echo "=== [5/8] venus-protocol ${VENUS_PROTOCOL_VERSION} ==="
HELPER_DIR="${WORK_DIR}/helpers/venus-protocol"
SRC_DIR="$(fetch_debian_source "venus-protocol" "$VENUS_PROTOCOL_VERSION" "pool/main/v/venus-protocol" "$HELPER_DIR")"
apply_overlay_to "$SRC_DIR"
install_build_deps "$SRC_DIR"
build_debian_source "$SRC_DIR"
install_generated_debs "$HELPER_DIR"

echo
echo "=== [6/8] libdrm ${LIBDRM_VERSION} (runtime para Mesa 26.3.x) ==="
HELPER_DIR="${WORK_DIR}/helpers/libdrm"
SRC_DIR="$(fetch_debian_source "libdrm" "$LIBDRM_VERSION" "pool/main/libd/libdrm" "$HELPER_DIR")"
apply_overlay_to "$SRC_DIR"
install_build_deps "$SRC_DIR"
build_debian_source "$SRC_DIR"
install_generated_debs "$HELPER_DIR"
copy_libdrm_runtime_debs "$HELPER_DIR"

echo
echo "=== [7/8] spirv-llvm-translator-22 ${SPIRV_LLVM_TRANSLATOR_VERSION} ==="
HELPER_DIR="${WORK_DIR}/helpers/spirv-llvm-translator-22"
SRC_DIR="$(fetch_debian_source "spirv-llvm-translator-22" "$SPIRV_LLVM_TRANSLATOR_VERSION" "pool/main/s/spirv-llvm-translator-22" "$HELPER_DIR")"
bash "${REPO_DIR}/scripts/patch-trixie.sh" "spirv-llvm-translator-22" "$SRC_DIR"
apply_overlay_to "$SRC_DIR"
install_build_deps "$SRC_DIR"
build_debian_source "$SRC_DIR"
install_generated_debs "$HELPER_DIR"
copy_translator_runtime_debs "$HELPER_DIR"

# ---------------------------------------------------------------------------
# Mesa
# ---------------------------------------------------------------------------

echo
echo "=== [8/8] Mesa ${MESA_VERSION} ==="
MESA_WORK="${WORK_DIR}/mesa"
SRC_DIR="$(fetch_debian_source "mesa" "$MESA_VERSION" "pool/main/m/mesa" "$MESA_WORK")"
bash "${REPO_DIR}/scripts/patch-trixie.sh" "mesa" "$SRC_DIR"
apply_overlay_to "$SRC_DIR"

NEW_VERSION="$(cd "$SRC_DIR" && dpkg-parsechangelog -S Version)"
EXPECTED_VERSION="${MESA_VERSION}+${LUDUS_SUFFIX}"
if [ "$NEW_VERSION" != "$EXPECTED_VERSION" ]; then
  echo "ERROR: versión resultante $NEW_VERSION != esperada $EXPECTED_VERSION" >&2
  exit 1
fi
echo "Versión de Mesa a construir: $NEW_VERSION"

install_build_deps "$SRC_DIR"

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

build_debian_source "$SRC_DIR"

echo "=== Recolectando paquetes de Mesa ==="
shopt -s nullglob
DEBS=("$MESA_WORK"/*.deb)
if [ "${#DEBS[@]}" -eq 0 ]; then
  echo "ERROR: dpkg-buildpackage no generó ningún .deb de Mesa" >&2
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
  echo "ERROR: no se recolectó ningún paquete de Mesa" >&2
  exit 1
fi

echo "=== Build completado: $count paquetes de Mesa + dependencias runtime en $OUT_DIR ==="
ls -lh "$OUT_DIR"
