# Notas sobre el empaquetado Debian de Mesa (actualizado a 26.3.3)

## Fuentes públicas de Debian

- Repositorio Git del equipo Debian X Strike Force:
  - https://salsa.debian.org/xorg-team/lib/mesa
  - Ramas: `debian-unstable` (desarrollo) y `debian-trixie-backports` (backport oficial, actualmente en 26.1.6)
- Paquete fuente en `unstable`/`sid`: https://packages.debian.org/source/sid/mesa (actualmente `26.3.3-1`)
- Paquete fuente en `trixie-backports`: https://packages.debian.org/source/trixie-backports/mesa (`26.1.6-1~bpo13+1`)
- Pool de Debian: https://deb.debian.org/debian/pool/main/m/mesa/
- Seguimiento de versiones: https://tracker.debian.org/pkg/mesa
- Documentación de Debian Backports: https://backports.debian.org/Contribute/
- Guía de builds en chroot limpio: https://wiki.debian.org/BuildingFormalBackports

Los `.dsc`, `.debian.tar.xz`, `Build-Depends` y logs de build son públicos. Este repo descarga el paquete fuente de `mesa` directamente del pool de Debian y lo reconstruye en un contenedor Debian 13 (trixie).

## Por qué no se usa directamente `trixie-backports`

`trixie-backports` ofrece actualmente Mesa `26.1.6-1~bpo13+1`; la versión upstream actual es **26.3.3** (publicada el 21 de diciembre de 2026; Debian unstable ya la tiene como `26.3.3-1`). El objetivo de este repo es construir Mesa 26.3.3 (y siguientes) para trixie manteniendo **todos** los drivers y features del empaquetado de Debian.

## Delta de Mesa 26.3.x respecto a 26.1.6 en trixie

El changelog de Debian de 26.1.6-1~bpo13+1 adaptó Mesa a trixie bajando LLVM a 19, `libdrm-dev` a 2.4.124 y usando `spirv-tools` en lugar de `spirv-tools-dev`. Para 26.3.3 el empaquetado de Debian unstable evolucionó y además aparecen requisitos nuevos:

| Requisito de Mesa 26.3.3 | En trixie / trixie-backports | Solución en este repo |
|---|---|---|
| LLVM 22 (`llvm-22-dev`, `libclang-22-dev`, `libclang-cpp22-dev`, `libclc-22`, `libclc-22-dev`, `llvm-spirv-22`, `libllvmspirvlib-22-dev`) | `llvm-22` y derivados están en trixie (`1:22.1.8-1~deb13u5`); no existen `llvm-spirv-22` ni `libllvmspirvlib-22-dev` | Se usa LLVM 22 de trixie; se reconstruye `spirv-llvm-translator-22` 22.1.7 (requiere `spirv-headers` más nuevo) y se publica `libllvmspirvlib22.1` |
| `libdrm-dev >= 2.4.134-3~` (meson exige `libdrm >= 2.4.133` para AMD) | trixie: `2.4.124-2` | Se reconstruye `libdrm` 2.4.134-3 y se publican sus librerías runtime |
| `libdisplay-info >= 0.3.0` (runtime `libdisplay-info3`) | trixie: `0.2.0-2` (`libdisplay-info2`) | Se reconstruye `libdisplay-info` 0.3.0-1 y se publica `libdisplay-info3` |
| `libwayland-client0 >= 1.24.0` | trixie: `1.23.1-3`; trixie-backports: `1.26.0-1~bpo13+1` | Se reconstruye `wayland` 1.26.0-1~bpo13+1 (fuente de backports) y se publican sus librerías runtime |
| `wayland-protocols` (meson 26.3.3 exige `>= 1.49`) | trixie: `1.44-1`; trixie-backports: `1.47-1~bpo13+1` | Se reconstruye `wayland-protocols` 1.50-1 (solo build-dep; no se publica) |
| `cbindgen >= 0.28` para NIL/NVK | trixie: `cbindgen` 0.27.0, pero también `cbindgen-web` 0.29.4 (instala `/usr/bin/cbindgen`) | `scripts/patch-trixie.sh` cambia la build-dep de Mesa a `cbindgen-web (>= 0.28)` |
| `spirv-tools-dev >= 2025.1~rc1` | trixie empaqueta headers/libs/binarios en `spirv-tools` 2025.1~rc1-1 (no existe `spirv-tools-dev`) | `scripts/patch-trixie.sh` cambia la build-dep a `spirv-tools` |
| `venus-protocol-dev` (nuevo en 26.3) | no existe en trixie | Se reconstruye `venus-protocol` 1.1.3-1 (solo build-dep; no se publica) |
| `spirv-headers >= 1.6.1+1.4.335.0` (para translator 22) | trixie: `1.6.1+1.4.309.0` | Se reconstruye `spirv-headers` 1.6.1+1.4.363.0-1 (solo build-dep) |
| `directx-headers-dev >= 1.619.1` | trixie: `1.614.1`; trixie-backports: `1.619.1` | Se instala desde `trixie-backports` (solo build-dep) |
| `gcc >= 15` en `spirv-llvm-translator-22` | trixie: gcc 14 | `scripts/patch-trixie.sh` relaja a `gcc`; el código es C++17 |
| `meson >= 1.7.0`, `rustc >= 1.78`, `bindgen >= 0.71`, `librust-*`, `wayland-protocols >= 1.41`, etc. | disponibles en trixie | Sin cambios |

Todas las versiones de dependencias reconstruidas están centralizadas en `configs/trixie-helpers.env`.

## Qué se publica y qué no

- **Se publican** los paquetes de Mesa (todos los binarios no-debug del empaquetado de Debian) y los paquetes **runtime** de las dependencias que Mesa 26.3.3 necesita más nuevas que trixie: `libdrm`, `libdisplay-info3`, `libwayland` y `libllvmspirvlib22.1`. Todos llevan el sufijo `+ludusv3` y los mismos flags x86-64-v3.
- **No se publican** las dependencias solo de build (`wayland-protocols`, `spirv-headers`, `venus-protocol`, `-dev`, `spirv-llvm-translator-22` binario/dev, `directx-headers-dev`, `cbindgen-web`): se instalan dentro del contenedor de compilación.

El empaquetado de Mesa no desactiva ningún driver/feature: se mantienen los valores por defecto del `debian/rules` de Debian unstable (RADV, radeonsi, ANV, iris, crocus, NVK, Venus, Rusticl/OpenCLC, VA-API, VDPAU, D3D12, lavapipe, etc.) y los mismos paquetes binarios.

## i386 en Debian 13

Desde trixie, `i386` ya no es una arquitectura regular con kernel/instalador propios; se mantiene como co-arquitectura para ejecutar software de 32 bits sobre amd64 (multiarch/chroot). Debian compila paquetes `i386` de Mesa y de las librerías necesarias, y el contenedor oficial `debian:13` para `linux/386` permite compilar nativamente sin cross-compilar. El baseline de i386 en Debian 13 es Pentium 4/SSE2; nuestros paquetes suben el requisito a x86-64-v3.

## Reproducibilidad y versionado

- El build recibe un `SOURCE_DATE_EPOCH` común desde el workflow/script local; `apply-overlay.sh` usa esa fecha en el changelog y `dpkg-buildpackage` la respeta.
- Versión resultante: `<versión-debian>+<sufijo>` (ej. `26.3.3-1+ludusv3`; helpers: `2.4.134-3+ludusv3`, `22.1.7-1+ludusv3`, etc.).
- Al ser paquetes locales por encima de los oficiales, se recomienda `apt-mark hold` en la máquina objetivo.

## Referencias de contexto

- Hilo público de `debian-backports` (diciembre 2026) sobre el salto de 26.1.6 a 26.3.2 en trixie, donde se identifican requisitos nuevos como `venus-protocol-dev` y `cbindgen >= 0.28`:
  https://www.mail-archive.com/debian-backports@lists.debian.org/msg00776.html
- Notas de release de Mesa 26.3.3: https://docs.mesa3d.org/relnotes/26.3.3.html
- Calendario de releases de Mesa: https://docs.mesa3d.org/release-calendar.html
