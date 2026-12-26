# Ludus-Mesa

Mesa recompilado para **Debian 13 (trixie)** con optimizaciones **x86-64-v3**, incluyendo paquetes de **64 bits (`amd64`) y 32 bits (`i386`)** para el stack gráfico que usa el gaming (Steam/Proton/Wine, RADV/ANV, OpenGL, Vulkan, VA-API/VDPAU, etc.).

> **Importante:** este repositorio es para construir paquetes `.deb` destinados a **otra instalación de Debian 13** (la PC objetivo). No está pensado para instalar este Mesa en la máquina que compila. La compilación se hace en contenedores `debian:13` (Docker) o en GitHub Actions; el host no se modifica.

## Estado actual

- Base de empaquetado: paquete fuente oficial de Debian `mesa` en `trixie-backports` (`26.1.6-1~bpo13+1` al crear el repo).
- Versión generada: `<versión-debian>+<sufijo>` (por defecto `26.1.6-1~bpo13+1+ludusv3`).
- Arquitecturas: `amd64` y `i386`.
- Requisito de CPU: **x86-64-v3** (Haswell / Excavator o superior: AVX2, FMA, BMI1/2, F16C, LZCNT, MOVBE…). Los paquetes `i386` también requieren x86-64-v3; no sirven para CPUs i386 reales.
- Se conserva el empaquetado de Debian (nombres de paquetes, dependencias, `Multi-Arch`, rutas, ICDs de Vulkan, etc.). Solo se añade el sufijo de versión y los flags de compilación.

## Paquetes incluidos

Se generan todos los paquetes binarios no-debug que produce el empaquetado de Debian para Mesa, entre ellos:

- `libgl1-mesa-dri`, `libglx-mesa0`, `libegl-mesa0`, `libgbm1`
- `mesa-libgallium`
- `mesa-vulkan-drivers` (RADV, ANV, NVK, lavapipe…)
- `mesa-opencl-icd` (Rusticl)
- `mesa-va-drivers`, `mesa-vdpau-drivers`
- `mesa-drm-shim`
- paquetes `-dev` (`mesa-common-dev`, `libgl1-mesa-dev`, etc.)

Los `.deb` de debug (`*-dbgsym_*`) se omiten para no inflar releases/artifacts.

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
   # Todos los .deb descargados (amd64 + i386). apt elige la arquitectura de cada uno.
   sudo apt-get install ./*.deb
   ```

   Si solo has descargado algunos, instala al menos los paquetes de runtime de ambas arquitecturas. Para un sistema con gaming lo habitual es instalar el conjunto completo `amd64` + `i386`.

4. Evita que `apt upgrade` sustituya estos paquetes por los oficiales:

   ```bash
   MESA_PKGS="libegl-mesa0 libgbm1 libgl1-mesa-dri libglx-mesa0 mesa-libgallium \
     mesa-opencl-icd mesa-vulkan-drivers mesa-drm-shim mesa-va-drivers mesa-vdpau-drivers"
   sudo apt-mark hold $MESA_PKGS
   ```

5. Verifica que se usa la versión de Ludus y que carga en ambas arquitecturas:

   ```bash
   dpkg-query -W -f='${Package} ${Architecture} ${Version}\n' \
     mesa-libgallium mesa-vulkan-drivers libgl1-mesa-dri | sort
   # Debe aparecer la versión ...+ludusv3 (amd64 y, si instalaste, i386)

   glxinfo -B
   vulkaninfo --summary
   ```

6. Rollback (volver a los paquetes oficiales de Debian):

   ```bash
   sudo apt-mark unhold $MESA_PKGS
   sudo apt-get install --reinstall --allow-downgrades \
     libegl-mesa0 libgbm1 libgl1-mesa-dri libglx-mesa0 mesa-libgallium \
     mesa-opencl-icd mesa-vulkan-drivers mesa-drm-shim mesa-va-drivers mesa-vdpau-drivers
   # Si apt sigue prefiriendo la versión local, desinstala primero los paquetes +ludusv3
   # o fija explícitamente la versión oficial (apt-cache madison <paquete>).
   ```

> Nota: si usas Flatpak o Snap para Steam, la aplicación puede usar la Mesa de su propio runtime/content snap (`mesa-2404` en Snap) en lugar de la Mesa del sistema. Steam nativo, Proton/Wine nativo y el resto de apps del sistema sí usan estos paquetes.

## Construir localmente (sin tocar el host)

Requisitos: Docker con contenedores Linux, conexión a Internet y ~15 GB libres. No hace falta instalar nada de Mesa en el host; se usan imágenes oficiales `debian:13` para `linux/amd64` y `linux/386`.

```bash
./scripts/build-local.sh
# o:
./scripts/build-local.sh --version 26.1.6-1~bpo13+1 --arch both --output dist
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

- `dist/amd64/*.deb`
- `dist/i386/*.deb`
- `dist/logs/build-<arch>.log`

En hosts x86_64 con kernel estándar (CONFIG_IA32_EMULATION) los contenedores `linux/386` se ejecutan de forma nativa; si tu kernel no soporta 32 bits, el build i386 fallará.

## GitHub Actions

### `Build Mesa (Debian 13, x86-64-v3)`

Workflow `workflow_dispatch`:

- `mesa_version`: versión del paquete fuente Debian (vacío = `.state/mesa_version.txt`).
- `architectures`: `both` (por defecto), `amd64` o `i386`.
- `suffix`: sufijo de versión (por defecto `ludusv3`).
- `release_tag`: tag de release (vacío = `mesa-ludus-<versión-saneada>`).

Pasos: descarga el paquete fuente desde `deb.debian.org`, aplica el overlay, instala build-deps en un contenedor Debian 13 limpio, compila y publica un Release con todos los `.deb` + `SHA256SUMS`. Si falla, sube el log como artifact.

### `Watch Debian trixie-backports Mesa & Dispatch builds`

Cada 6 horas (o manualmente) consulta `trixie-backports/main/source` en Debian, compara con `.state/mesa_version.txt`, actualiza el estado y despacha un build si hay una versión nueva. Solo sigue la versión de Mesa disponible en `trixie-backports`; no intenta todavía backports propios de versiones más nuevas (ver más abajo).

## Cómo se construye

- Se descarga el `.dsc` y sus ficheros asociados del pool de Debian (`pool/main/m/mesa/`).
- Se aplica `scripts/apply-overlay.sh`: añade al changelog la versión `+<sufijo>` y documenta arquitectura/flags. No se modifican parches ni reglas de Debian.
- Los flags se añaden vía `DEB_CFLAGS_APPEND` / `DEB_CXXFLAGS_APPEND` (mecanismo estándar de `dpkg-buildflags`), que el `debian/rules` de Mesa ya consume mediante `dh_auto_configure`. Se mantienen los flags de hardening de Debian y su `optimize=-lto` (sin LTO por ahora).
- Flags por arquitectura en `configs/flags/`:
  - `amd64.flags`: `-O3 -march=x86-64-v3 -mtune=generic`
  - `i386.flags`: `-O3 -mavx -mavx2 -mfma -mbmi -mbmi2 -mf16c -mlzcnt -mmovbe -mpopcnt -msse4.2`
    (no existe nivel psABI `x86-64-v3` para i386; se activan explícitamente las mismas extensiones).
- Se usa el toolchain y las dependencias de Debian 13 (`gcc-14`, `llvm-19`, `libdrm 2.4.124`, etc.) más lo que haya en `trixie-backports` como build-dep (p. ej. `directx-headers-dev`).
- Rusticl/OpenCL se compila con el `rustc` de Debian; los flags C/C++ no afectan al código Rust.

Más detalles del empaquetado y de cómo adaptar versiones más nuevas: [`docs/debian-backports.md`](docs/debian-backports.md).

## Estructura

```
.github/workflows/
  build-mesa.yml          # build + release
  Mesa-Watcher.yml        # watcher de trixie-backports
configs/flags/
  amd64.flags
  i386.flags
scripts/
  apply-overlay.sh        # changelog + versión +ludusv3
  build-in-container.sh   # build dentro de Debian 13 (Docker)
  build-local.sh          # atajo local con Docker
  latest-backports-version.sh
.state/mesa_version.txt   # última versión vista en trixie-backports
docs/debian-backports.md
```

## Alcance y limitaciones

- **Rendimiento:** el beneficio de recompilar Mesa con `-march=x86-64-v3` es modesto (típicamente ~1–3% en la parte CPU del driver; ACO no se acelera por estos flags y en iGPU suele mandar el ancho de banda de memoria). No es un cambio mágico.
- **NVIDIA propietario:** no usa Mesa para OpenGL/Vulkan; el beneficio aplica sobre todo a AMD (RADV/radeonsi), Intel (ANV/iris/crocus), Nouveau/NVK y software rasterizer.
- **Versión:** de momento se recompila la versión que Debian publica en `trixie-backports` (26.1.6). Saltar a Mesa 26.3.x requiere backportear/ajustar dependencias nuevas (LLVM 22→19, `libdrm`, `venus-protocol-dev`, `cbindgen >= 0.28`, etc.); está documentado en `docs/debian-backports.md`.
- **32 bits:** Debian 13 mantiene `i386` solo como co-arquitectura sobre amd64 (sin kernel/instalador propios). Los paquetes `i386` generados requieren CPU x86-64-v3.

## Licencia

MIT (ver `LICENSE`). Mesa y el empaquetado de Debian conservan sus licencias originales.
