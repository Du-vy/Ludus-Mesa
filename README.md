# Ludus-Mesa

Mesa **actualizado** (Última versión empaquetada en Debian unstable: **26.3.3**) recompilado para **Debian 13 (trixie)** con optimizaciones **x86-64-v3**, incluyendo paquetes de **64 bits (`amd64`) y 32 bits (`i386`)** y **sin desactivar drivers ni features** respecto al empaquetado de Debian.

> **Importante:** este repositorio sirve para construir paquetes `.deb` destinados a **otra instalación de Debian 13** (la PC objetivo). No está pensado para instalar este Mesa en la máquina que compila. La compilación se hace en contenedores `debian:13` (Docker) o en GitHub Actions; el host no se modifica.

## Estado actual

- Fuente: paquete fuente oficial de Debian `mesa` en **unstable/sid** (`26.3.3-1`, que corresponde a Mesa upstream 26.3.3, publicado el 21 de diciembre de 2026).
- **No** es el `26.1.6-1~bpo13+1` de `trixie-backports`: el repo apunta a la versión más reciente de Mesa disponible en Debian.
- Versión generada: `<versión-debian>+<sufijo>` (por defecto `26.3.3-1+ludusv3`).
- Arquitecturas: `amd64` y `i386`.
- Requisito de CPU: **x86-64-v3** (Haswell / Excavator o superior: AVX2, FMA, BMI1/2, F16C, LZCNT, MOVBE…). Los paquetes `i386` también requieren x86-64-v3; no sirven para CPUs i386 reales.
- Se conserva el empaquetado de Debian: mismos drivers (RADV, radeonsi, ANV, iris, NVK, Venus, Rusticl/OpenCL, VA-API, VDPAU, D3D12, etc.), mismos paquetes binarios, dependencias, `Multi-Arch`, rutas e ICDs de Vulkan. Solo se adaptan dependencias de compilación a trixie y se añaden flags/versión de LudusOS.

## Paquetes que genera el build

### Paquetes de Mesa

Se generan todos los paquetes binarios no-debug del empaquetado de Debian para Mesa, entre ellos:

- `libgl1-mesa-dri`, `libglx-mesa0`, `libegl-mesa0`, `libgbm1`
- `mesa-libgallium`
- `mesa-vulkan-drivers` (RADV, ANV, NVK, lavapipe, Venus…)
- `mesa-opencl-icd` (Rusticl/CLC)
- `mesa-va-drivers`, `mesa-vdpau-drivers`
- `mesa-drm-shim`
- paquetes `-dev` (`mesa-common-dev`, `libgl1-mesa-dev`, etc.)

Los `.deb` de debug (`*-dbgsym_*`) se omiten para no inflar releases/artifacts.

### Dependencias runtime reconstruidas e incluidas en el Release

Mesa 26.3.3 necesita versiones más nuevas que las de trixie stable de algunas librerías. Para no desactivar features, el build las reconstruye en el contenedor trixie (con los mismos flags x86-64-v3) y publica sus paquetes runtime junto a Mesa:

- **libdrm 2.4.134-3+ludusv3** (`libdrm2`, `libdrm-common`, `libdrm-amdgpu1`, `libdrm-intel1`, `libdrm-radeon1`, `libdrm-nouveau2`, `libdrm-freedreno1`): Mesa 26.3.x requiere `libdrm >= 2.4.133`; trixie tiene 2.4.124.
- **libdisplay-info3 0.3.0-1+ludusv3**: `mesa-vulkan-drivers` requiere `libdisplay-info >= 0.3.0`; trixie tiene 0.2.0.
- **libwayland 1.26** (`libwayland-client0`, `libwayland-server0`, `libwayland-cursor0`, `libwayland-egl1`): Mesa requiere `libwayland-client0 >= 1.24.0`; trixie tiene 1.23.1. Se parte del paquete fuente de `trixie-backports` (`1.26.0-1~bpo13+1`).
- **libllvmspirvlib22.1 22.1.7-1+ludusv3**: `mesa-opencl-icd` (Rusticl/CLC) enlaza con `LLVMSPIRVLib`; trixie no tiene `spirv-llvm-translator-22`.

Se construyen además dependencias **solo de compilación** dentro del contenedor (no se publican): `wayland-protocols 1.50`, `spirv-headers 1.6.1+1.4.363.0`, `venus-protocol 1.1.3`, y los `-dev`/herramientas de las anteriores. Trixie ya aporta `llvm-22`/`libclang-22`/`libclc-22`, `cbindgen-web 0.29.4` (instala `/usr/bin/cbindgen`), `spirv-tools 2025.1~rc1`, `rustc 1.85`, etc.; `directx-headers-dev >= 1.619.1` viene de `trixie-backports`.

## Instalación en la PC Debian 13 objetivo

1. Descarga los assets del Release (o cópialos desde `dist/`) junto con `SHA256SUMS` y verifica:

   ```bash
   sha256sum -c SHA256SUMS
   ```

2. Habilita `i386` si vas a instalar los paquetes de 32 bits (recomendado para gaming):

   ```bash
   sudo dpkg --add-architecture i386
   sudo apt-get update
   ```

3. Instala los `.deb` con `apt` (no con `dpkg -i` a secas, para resolver dependencias):

   ```bash
   # Todos los .deb descargados (Mesa + dependencias runtime, amd64 + i386).
   sudo apt-get install ./*.deb
   ```

   El conjunto incluye a propósito los paquetes runtime de `libdrm`, `libdisplay-info`, `libwayland` y `libllvmspirvlib22.1` que Mesa 26.3.3 necesita; `apt` los instalará/actualizará junto con Mesa. Para gaming lo habitual es instalar el conjunto completo `amd64` + `i386`.

4. Evita que `apt upgrade` sustituya estos paquetes por los oficiales:

   ```bash
   MESA_PKGS="libegl-mesa0 libgbm1 libgl1-mesa-dri libglx-mesa0 mesa-libgallium \
     mesa-opencl-icd mesa-vulkan-drivers mesa-drm-shim mesa-va-drivers mesa-vdpau-drivers \
     libdrm2 libdrm-common libdrm-amdgpu1 libdrm-intel1 libdrm-radeon1 libdrm-nouveau2 \
     libdrm-freedreno1 libdisplay-info3 libwayland-client0 libwayland-server0 \
     libwayland-cursor0 libwayland-egl1 libllvmspirvlib22.1"
   sudo apt-mark hold $MESA_PKGS
   ```

   (Si prefieres no retener `libwayland`/`libdrm`, ten en cuenta que un update oficial de Debian podría reemplazarlos por versiones más antiguas incompatibles con este Mesa.)

5. Verifica que se usa la versión de Ludus y que carga en ambas arquitecturas:

   ```bash
   dpkg-query -W -f='${Package} ${Architecture} ${Version}\n' \
     mesa-libgallium mesa-vulkan-drivers libgl1-mesa-dri | sort
   # Debe aparecer la versión 26.3.3-1+ludusv3 (amd64 y, si instalaste, i386)

   dpkg-query -W -f='${Package} ${Architecture} ${Version}\n' \
     libdrm2 libdisplay-info3 libwayland-client0 libllvmspirvlib22.1 | sort

   glxinfo -B
   vulkaninfo --summary
   ```

6. Rollback (volver a los paquetes oficiales de Debian 13):

   ```bash
   sudo apt-mark unhold $MESA_PKGS
   sudo apt-get install --reinstall --allow-downgrades \
     libegl-mesa0 libgbm1 libgl1-mesa-dri libglx-mesa0 mesa-libgallium \
     mesa-opencl-icd mesa-vulkan-drivers mesa-drm-shim mesa-va-drivers mesa-vdpau-drivers \
     libdrm2 libdrm-common libdrm-amdgpu1 libdrm-intel1 libdrm-radeon1 libdrm-nouveau2 \
     libdrm-freedreno1 libwayland-client0 libwayland-server0 libwayland-cursor0 libwayland-egl1
   # libdisplay-info3 y libllvmspirvlib22.1 pueden quedar sin uso; revisa con apt autoremove.
   # Si apt sigue prefiriendo versiones locales, fija explícitamente las oficiales con
   # apt-cache madison <paquete> o desinstala primero los paquetes +ludusv3.
   ```

> Nota: si usas Flatpak o Snap para Steam, la aplicación puede usar la Mesa de su propio runtime/content snap (`mesa-2404` en Snap) en lugar de la Mesa del sistema. Steam nativo, Proton/Wine nativo y el resto de apps del sistema sí usan estos paquetes.

## Construir localmente (sin tocar el host)

Requisitos: Docker con contenedores Linux, conexión a Internet y ~20 GB libres. No hace falta instalar nada de Mesa en el host; se usan imágenes oficiales `debian:13` para `linux/amd64` y `linux/386`.

```bash
./scripts/build-local.sh
# o:
./scripts/build-local.sh --version 26.3.3-1 --arch both --output dist
```

Opciones:

```
--version <ver>    Versión del paquete fuente Debian (por defecto .state/mesa_version.txt)
--arch <arch>      both | amd64 | i386 (por defecto both)
--suffix <sufijo>  Sufijo de versión (por defecto ludusv3)
--output <dir>     Directorio de salida (por defecto ./dist)
--jobs <n>         Paralelismo dentro del contenedor (por defecto nproc)
```

Resultados:

- `dist/amd64/*.deb` y `dist/i386/*.deb` (Mesa + dependencias runtime)
- `dist/logs/build-<arch>.log`

En hosts x86_64 con kernel estándar (CONFIG_IA32_EMULATION) los contenedores `linux/386` se ejecutan de forma nativa; si tu kernel no soporta 32 bits, el build i386 fallará.

Qué hace el script dentro del contenedor Debian 13:

1. Reconstruye e instala `wayland 1.26`, `libdisplay-info 0.3.0`, `wayland-protocols 1.50`, `spirv-headers 1.4.363`, `venus-protocol 1.1.3`, `libdrm 2.4.134` y `spirv-llvm-translator-22 22.1.7` (las versiones están en `configs/trixie-helpers.env`).
2. Aplica `scripts/patch-trixie.sh` al `debian/` de Mesa y al de `spirv-llvm-translator-22` (solo cambios de build-deps/rules para trixie, sin desactivar drivers).
3. Añade el sufijo `+ludusv3` en `debian/changelog` y compila con los flags de `configs/flags/`.
4. Copia a la salida todos los paquetes de Mesa y los paquetes runtime de las dependencias reconstruidas.

## GitHub Actions

### `Build Mesa (Debian 13, x86-64-v3)`

Workflow `workflow_dispatch`:

- `mesa_version`: versión del paquete fuente Debian (vacío = `.state/mesa_version.txt`; actualmente `26.3.3-1`).
- `architectures`: `both` (por defecto), `amd64` o `i386`.
- `suffix`: sufijo de versión (por defecto `ludusv3`).
- `release_tag`: tag de release (vacío = `mesa-ludus-<versión-saneada>`).

Pasos: descarga el paquete fuente desde `deb.debian.org`, construye e instala las dependencias adaptadas a trixie, aplica el overlay, compila Mesa en contenedores Debian 13 limpios y publica un Release con todos los `.deb` + `SHA256SUMS`. Si falla, sube el log como artifact.

### `Watch Debian unstable Mesa & Dispatch builds`

Cada 6 horas (o manualmente) consulta `sid/main/source` en Debian, compara con `.state/mesa_version.txt`, actualiza el estado y despacha un build si hay una versión nueva de Mesa en unstable. Como Debian unstable suele empaquetar las releases de Mesa upstream (26.3.3 actual; 26.3.4 prevista para finales de diciembre), el watcher sigue esa vía. No sigue todavía releases upstream antes de que aparezcan empaquetadas en Debian.

## Cómo se construye

- Se descarga el `.dsc` y sus ficheros asociados del pool de Debian (`https://deb.debian.org/debian/pool/main/...`); `dpkg-source` verifica los checksums al extraer.
- `scripts/apply-overlay.sh` añade la versión `+<sufijo>` y documenta arquitectura/flags en el changelog. No se modifican parches de Mesa.
- `scripts/patch-trixie.sh` aplica cambios mínimos de empaquetado para trixie:
  - Mesa: `cbindgen` (0.27 en trixie) → `cbindgen-web` (0.29.4 en trixie, provee `/usr/bin/cbindgen`); `spirv-tools-dev` → `spirv-tools` (trixie los empaqueta juntos).
  - `spirv-llvm-translator-22`: relaja `gcc >= 15` a `gcc` (gcc 14 de trixie; C++17) y desactiva solo su suite de tests (usa `lit`); no afecta a la librería ni a Mesa.
- Los flags se añaden vía `DEB_CFLAGS_APPEND` / `DEB_CXXFLAGS_APPEND` (mecanismo estándar de `dpkg-buildflags`), que el `debian/rules` de Mesa ya consume mediante `dh_auto_configure`. Se mantienen los flags de hardening de Debian y su `optimize=-lto` (sin LTO por ahora). Se usa `SOURCE_DATE_EPOCH` para builds reproducibles.
- Flags por arquitectura en `configs/flags/`:
  - `amd64.flags`: `-O3 -march=x86-64-v3 -mtune=generic`
  - `i386.flags`: `-O3 -mavx -mavx2 -mfma -mbmi -mbmi2 -mf16c -mlzcnt -mmovbe -mpopcnt -msse4.2`
    (no existe nivel psABI `x86-64-v3` para i386; se activan explícitamente las mismas extensiones).
- Se usa el toolchain de Debian 13: `gcc-14`, `llvm-22` (disponible en trixie), `libclang-22-dev`, `libclc-22`, etc. No se rebaja LLVM.
- Rusticl/OpenCL se compila con `rustc` de trixie; los flags C/C++ no afectan al código Rust.

Más detalles del empaquetado y de las dependencias adaptadas: [`docs/debian-backports.md`](docs/debian-backports.md).

## Estructura

```
.github/workflows/
  build-mesa.yml          # build + release
  Mesa-Watcher.yml        # watcher de Debian unstable (sid)
configs/
  flags/amd64.flags
  flags/i386.flags
  trixie-helpers.env      # versiones de dependencias a reconstruir
scripts/
  apply-overlay.sh        # changelog + versión +ludusv3
  patch-trixie.sh         # adaptación mínima de packaging a trixie
  build-in-container.sh   # build dentro de Debian 13 (Docker)
  build-local.sh          # atajo local con Docker
  latest-debian-version.sh
.state/mesa_version.txt   # última versión vista en Debian unstable
docs/debian-backports.md
```

## Alcance y limitaciones

- **Rendimiento:** el beneficio de recompilar Mesa con `-march=x86-64-v3` es modesto (típicamente ~1–3% en la parte CPU del driver; ACO no se acelera por estos flags y en iGPU suele mandar el ancho de banda de memoria). No es un cambio mágico.
- **NVIDIA propietario:** no usa Mesa para OpenGL/Vulkan; el beneficio aplica sobre todo a AMD (RADV/radeonsi), Intel (ANV/iris/crocus), Nouveau/NVK y software rasterizer.
- **Versión:** se parte del empaquetado de Debian unstable (26.3.3-1). Cuando Debian empaquete una versión más nueva (26.3.4, 27.0…), el watcher la detectará; puede requerir actualizar `configs/trixie-helpers.env` o `scripts/patch-trixie.sh` si cambian build-deps.
- **32 bits:** Debian 13 mantiene `i386` solo como co-arquitectura sobre amd64 (sin kernel/instalador propios). Los paquetes `i386` generados requieren CPU x86-64-v3.
- **Primer build en CI:** el pipeline está preparado para compilar todas las dependencias y Mesa, pero aún no se ha ejecutado en Actions; si algo falla, el log queda como artifact para ajustar versiones/parches.

## Licencia

MIT (ver `LICENSE`). Mesa y el empaquetado de Debian conservan sus licencias originales.
