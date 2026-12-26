#!/usr/bin/env bash
# Adapta el empaquetado de Debian unstable/testing para poder construirlo en
# Debian 13 (trixie) sin desactivar drivers ni features.
#
# Uso: ./patch-trixie.sh <paquete> <directorio-fuente-extraido>
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "Uso: $0 <paquete> <directorio-fuente>" >&2
  exit 2
fi

PACKAGE=$1
SRC_DIR=$2

if [ ! -d "$SRC_DIR/debian" ]; then
  echo "ERROR: no existe $SRC_DIR/debian" >&2
  exit 1
fi

cd "$SRC_DIR"

case "$PACKAGE" in
  mesa)
    # Mesa 26.3.x usa cbindgen >= 0.28 (NIL/NVK). Trixie tiene cbindgen 0.27,
    # pero también cbindgen-web 0.29.4, que instala /usr/bin/cbindgen.
    #
    # Trixie empaqueta spirv-tools con headers/libs/binarios en un solo paquete
    # (no existe spirv-tools-dev).
    for f in debian/control.in debian/control; do
      [ -f "$f" ] || continue
      sed -i \
        -e 's/^ cbindgen (>= 0\.25)/ cbindgen-web (>= 0.28)/' \
        -e 's/^ spirv-tools-dev (>= 2025\.1~rc1)/ spirv-tools (>= 2025.1~rc1)/' \
        "$f"
    done

    for f in debian/control.in debian/control; do
      [ -f "$f" ] || continue
      grep -q '^ cbindgen-web (>= 0.28)' "$f" || {
        echo "ERROR: no se pudo adaptar cbindgen en $f" >&2
        exit 1
      }
      grep -q '^ spirv-tools (>= 2025.1~rc1)' "$f" || {
        echo "ERROR: no se pudo adaptar spirv-tools en $f" >&2
        exit 1
      }
    done
    echo "mesa: control adaptado a trixie (cbindgen-web, spirv-tools)"
    ;;

  spirv-llvm-translator-22)
    # Trixie tiene gcc 14 (el paquete de sid exige gcc >= 15 solo por el
    # toolchain por defecto de sid). El código es C++17 y compila con gcc 14.
    # Trixie no tiene el paquete separado spirv-tools-dev; usa spirv-tools.
    # Desactivamos la suite de tests (requiere lit y mucho disco); solo
    # necesitamos la librería y headers para construir Mesa.
    sed -i \
      -e 's/^ gcc (>= 4:15),$/ gcc,/' \
      -e '/^ spirv-tools-dev,$/d' \
      debian/control

    grep -q '^ gcc,$' debian/control || {
      echo "ERROR: no se pudo relajar la dependencia de gcc" >&2
      exit 1
    }
    if grep -q '^ spirv-tools-dev,$' debian/control; then
      echo "ERROR: sigue presente spirv-tools-dev en debian/control" >&2
      exit 1
    fi

    python3 - debian/rules <<'PY'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()

text = text.replace("-DLLVM_SPIRV_INCLUDE_TESTS=ON", "-DLLVM_SPIRV_INCLUDE_TESTS=OFF")
pattern = re.compile(r"override_dh_auto_test:\n(?:.*\n)*?endif\n")
new_text, count = pattern.subn("override_dh_auto_test:\n\t@true\n", text, count=1)
if count != 1:
    raise SystemExit("ERROR: no se encontró el bloque override_dh_auto_test en debian/rules")

path.write_text(new_text)
PY
    echo "spirv-llvm-translator-22: control/rules adaptados a trixie"
    ;;

  *)
    echo "Sin parches trixie específicos para $PACKAGE"
    ;;
esac
