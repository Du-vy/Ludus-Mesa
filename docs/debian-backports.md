# Notas sobre el empaquetado Debian de Mesa

## Fuentes públicas de Debian

- Repositorio Git del equipo Debian X Strike Force:
  - https://salsa.debian.org/xorg-team/lib/mesa
  - Rama de backports: `debian-trixie-backports` (y `wip-debian-trixie-backports`)
- Paquete fuente y binarios: https://packages.debian.org/source/trixie-backports/mesa
- Pool de Debian: https://deb.debian.org/debian/pool/main/m/mesa/
- Seguimiento de versiones: https://tracker.debian.org/pkg/mesa
- Documentación de Debian Backports: https://backports.debian.org/Contribute/
- Guía de builds en chroot limpio: https://wiki.debian.org/BuildingFormalBackports

Los `.dsc`, `.debian.tar.xz` y los `Build-Depends` son públicos, al igual que los logs de build y buildinfo de Debian. No hace falta ser Debian Developer para reconstruir localmente; solo para subir a `trixie-backports` oficial.

## Qué hace Debian para backportear Mesa 26.1.6 a trixie

El changelog de `mesa (26.1.6-1~bpo13+1) trixie-backports` documenta el delta respecto a unstable:

- Rebuild para `trixie-backports`.
- Bajar `libdrm-dev` a `>= 2.4.124-1` (versión de trixie).
- Bajar el toolchain LLVM a **19** (en unstable era 21/22).
- Usar `spirv-tools` en vez de `spirv-tools-dev` (no existe en trixie).
- Para 26.1.2 se menciona además `directx-headers-dev >= 1.619.1` (disponible en `trixie-backports`).

Nuestro repo parte de ese paquete fuente ya adaptado y solo añade:

1. Un sufijo de versión `+<suffix>` en `debian/changelog` (`scripts/apply-overlay.sh`).
2. Flags C/C++ optimizados vía `DEB_CFLAGS_APPEND`/`DEB_CXXFLAGS_APPEND`.

No se parchea Mesa ni se cambian los drivers compilados: se usa la receta de Debian tal cual (incluye Rusticl/OpenCL, NVK, ANV, RADV, radeonsi, etc.).

## Estado de i386 en Debian 13

Desde trixie, `i386` ya no es una arquitectura regular con kernel/instalador propios; se mantiene como co-arquitectura para ejecutar software de 32 bits sobre amd64 (multiarch/chroot). Aun así Debian compila y publica paquetes `i386` de Mesa en `trixie-backports`, y las build-dependencies i386 existen. En el contenedor oficial `debian:13` para `linux/386` se puede compilar Mesa i386 nativamente sin cross-compilar. El baseline de i386 en Debian 13 es Pentium 4/SSE2; nuestros paquetes suben el requisito a x86-64-v3.

## Qué haría falta para Mesa 26.3.x en trixie

De momento este repo **no** hace un backport propio de versiones más nuevas que las de `trixie-backports`. Como referencia, en diciembre de 2026 Debian testing/unstable iba por Mesa 26.3.x y el salto desde 26.1.6 añade requisitos que trixie no cumple, por ejemplo:

- `llvm-22` / `libclang-22` / `libclc-22` / `libllvmspirvlib-22-dev` (trixie tiene LLVM 19).
- `libdrm-dev >= 2.4.134-3~` (trixie tiene 2.4.124).
- `venus-protocol-dev` (añadido a build-deps en 26.3.1).
- `cbindgen >= 0.28` para NIL/NVK (trixie tiene 0.27, que genera un `nil.h` vacío; testing tiene 0.29.4 y en trixie existe `rust-cbindgen-web` 0.29.4 como posible atajo para el ejecutable).
- Otros ajustes de build-deps/empaquetado (p. ej. `meson >= 1.7.0`, `wayland-protocols >= 1.41`, `spirv-tools-dev`, etc.).

En la lista `debian-backports` hay un hilo público de diciembre de 2026 analizando precisamente el backport de 26.3.2-2 a trixie. Para ir más allá de 26.1.6 habría que:

1. Tomar el `debian/` de unstable/experimental de la versión objetivo.
2. Reaplicar el delta de backport de `debian-trixie-backports` (LLVM 19, spirv-tools, libdrm, etc.) o backportear antes las dependencias necesarias.
3. Adaptar parches si Mesa nuevo deja de compilar con LLVM 19 o requiere APIs nuevas.
4. Opcionalmente, para un objetivo puramente gaming, desactivar features que arrastran dependencias pesadas (Rusticl/OpenCL, etc.), documentando exactamente qué se incluye.

Mientras tanto, el watcher sigue la versión validada de `trixie-backports`, que es la opción más segura y reproducible.
