Cómo compilar el kernel SDM439 4.19 para Redmi 8A (olivelite)
==============================================================

Este documento cuenta mi experiencia compilando el kernel 4.19 del
Redmi 8A para que funcione con Clang 19 (ANDROID21). Si tienes un
SDM439 o un clon (olivelite, olivewood, cereus), esto te va a servir.

Linux 4.19.325, basado en android-4.19-stable de AOSPA.

**Distribución:** Arch Linux. Mi máquina tiene 23 GB de RAM, y aún así
la compilación se pone justa. El paso final (`ld`) consume mucha memoria
porque linkea todo el kernel. **Necesitás mínimo 20 GB de RAM disponibles,
si no la compilación falla por falta de memoria.**

**Toolchains disponibles en mi máquina:**

| Toolchain | Versión | Ruta |
|-----------|---------|------|
| **ANDROID21** | Clang 19.0.1 (usado) | `/home/Tiopaz/NewSystem/Movil/Compiladores/ANDROID21` |
| ANDROID15 | Clang 18.0.1 | `/home/Tiopaz/NewSystem/Movil/Compiladores/ANDROID15` |
| proton-clang | Clang 13.0.0 | `/home/Tiopaz/NewSystem/Movil/Compiladores/proton-clang` |

Este kernel lo compilo con **Clang 19.0.1 (ANDROID21)**, el mismo que usa
Jprimero. Con Clang 13 (proton) también compila sin los parches de
compatibilidad, pero Clang 19 es más estricto y tuve que arreglar varios
errores.

**Linking:** la etapa de `ld` (linkear la imagen final del kernel) es
la que más RAM consume. Si tenés menos de 20 GB, la compilación puede
morir con un error de memoria o congelar la máquina. Asegurate de tener
suficiente swap si estás justo.

---------------------------------------------------------------------------
Requisitos
---------------------------------------------------------------------------

Necesitas tres cosas:

1. **Clang 19.0.1** — yo usé el ANDROID21 que usa Jprimero.
   Debe estar en `/home/Tiopaz/NewSystem/Movil/Compiladores/ANDROID21/bin/`.

2. **aarch64-linux-gnu-** — las binutils de GNU (para el linkeado).
   En Ubuntu/Debian: `sudo apt install gcc-aarch64-linux-gnu`

3. **Linux x86_64** — cualquier distro moderna sirve.

---------------------------------------------------------------------------
Paso 1: La configuración
---------------------------------------------------------------------------

El kernel de AOSPA ya tiene su configuración (`vauxite.config`). Esa
config la saqué del kernel funcional de Jprimero.

Pero hay una trampa: **hay que desactivar KGDB**. Clang 19 lo rechaza
porque el inline asm del depurador usa un constraint que Clang no acepta.

```bash
export ANDROID21=/home/Tiopaz/NewSystem/Movil/Compiladores/ANDROID21
export PATH=$ANDROID21/bin:$PATH
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-

rm -rf out && mkdir out
cp vauxite.config out/.config

# Esto es obligatorio si usas Clang 19:
scripts/config --file out/.config \
    -d CONFIG_KGDB \
    -d CONFIG_KGDB_SERIAL_CONSOLE \
    -d CONFIG_KGDB_TESTS \
    -d CONFIG_KGDB_KDB

make O=out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
```

Si no desactivas KGDB, la compilación va a fallar con un error en
`arch/arm64/include/asm/kgdb.h`. Te explico por qué más abajo.

---------------------------------------------------------------------------
Paso 2: Compilar
---------------------------------------------------------------------------

```bash
make O=out -j$(nproc) \
    ARCH=arm64 \
    CROSS_COMPILE=aarch64-linux-gnu- \
    CC=clang \
    CLANG_TRIPLE=aarch64-linux-gnu- \
    LLVM_IAS=1 \
    KCFLAGS="-Wno-error"
```

**Explicación de cada flag:**

| Flag | Qué hace | Por qué es necesario |
|------|----------|---------------------|
| `CC=clang` | Usa Clang como compilador en vez de GCC | Sin esto compila con GCC, pero queremos Clang 19 |
| `CLANG_TRIPLE=aarch64-linux-gnu-` | Le dice a Clang que compile para ARM64 | Necesario para que genere código de 64 bits |
| `LLVM_IAS=1` | Usa el ensamblador de LLVM | Si no, usa el de GNU y a veces hay diferencias |
| `KCFLAGS="-Wno-error"` | Los warnings no detienen la compilación | **Clave.** Clang 19 encuentra warnings que GCC no veía. Sin esto, la compilación se detiene a medio camino. |

Cuando termine, los archivos que necesitas están en:

- `out/arch/arm64/boot/Image.gz-dtb` — el kernel + device tree
- `out/arch/arm64/boot/dtbo.img` — el dtbo overlay

---------------------------------------------------------------------------
Paso 3: Empaquetar y flashear
---------------------------------------------------------------------------

Necesitas una plantilla AnyKernel3 o LOLZ (META-INF/, tools/,
anykernel.sh). Copias los archivos y comprimís:

```bash
mkdir -p /tmp/package
cp out/arch/arm64/boot/Image.gz-dtb /tmp/package/
cp out/arch/arm64/boot/dtbo.img /tmp/package/
# Copiar META-INF/, tools/, anykernel.sh de una plantilla
zip -r9 kernel.zip .
```

Llevas `kernel.zip` al teléfono, reinicias en OrangeFox / TWRP,
lo flasheas desde `/sdcard1/` y reinicias.

También podés usar el script automático `./build-aospa.sh` que hace
todo de una (clean, config, build), pero igual tenés que empaquetar
a mano porque no incluye la plantilla.

---------------------------------------------------------------------------
Problema 1: Clang 19 no compila el código original
---------------------------------------------------------------------------

El kernel 4.19 fue escrito para GCC. Cuando lo compilás con Clang 19,
te tira tres errores que no existían antes.

**Error 1 — kgdb.h:**
```
error: constraint 'I' is not a valid register constraint
```
La línea problemática: `asm volatile("brk %0" : : "I"(0x401));`

Clang 19 no acepta `"I"` (constante inmediata) para una instrucción
`brk`. Solo GCC lo permitía. La solución más simple: vaciar la función
`arch_kgdb_breakpoint()`. KGDB es el depurador del kernel, no lo usa
nadie en un teléfono.

**Error 2 — stack_pointer.h:**
```
error: can't declare 'register' variable with 'asm' qualifier inside function
```
El código original declaraba `register unsigned long current_stack_pointer asm("sp");`.
Clang 19 no permite agarrar el stack pointer con una variable de registro.

Solución: convertirlo en una macro que hace `mov %0, sp` directamente
en el ensamblador.

**Error 3 — gettimeofday.h:**
```
error: 'asm' specifier for register variable is unsupported
```
Tres variables declaradas como `register ... asm("x0")`, `asm("x1")`,
`asm("x8")`. Clang 19 rechaza las tres.

Solución: pasar los registros como argumentos del bloque asm en vez
de declararlos como variables de registro. El `x8` se mueve a mano
con un `mov` antes de la instrucción SVC.

**Resumen de parches:**

| Archivo | El error | Cómo lo arreglé |
|---------|----------|-----------------|
| `arch/arm64/include/asm/kgdb.h` | `"I"(0x401)` no es válido en Clang 19 | Vacié la función `arch_kgdb_breakpoint()` |
| `arch/arm64/include/asm/stack_pointer.h` | `register ... asm("sp")` no permitido | Macro con `mov %0, sp` |
| `arch/arm64/include/asm/vdso/gettimeofday.h` | `register ... asm("x0/x1/x8")` no permitido | Argumentos asm normales + mov para x8 |

Ninguno de estos cambios modifica cómo funciona el kernel. Solo hacen
que compile con Clang 19. Si usás GCC o Clang 14-17, no los necesitás.

Además: el flag `KCFLAGS="-Wno-error"` y desactivar KGDB son obligatorios.
Sin eso, no compila.

---------------------------------------------------------------------------
Problema 2: La pantalla se despierta sola
---------------------------------------------------------------------------

Después de loguear compilar y tener el kernel funcionando, apareció otro
problema: cuando apagaba la pantalla, el teléfono se despertaba solo a
los ~4.5 segundos. En los logs se veía:

```
WAKE_REASON_GESTURE
com.android.systemui:UNLOCK_DREAMING
```

Este fue el más difícil de resolver, y al principio me equivoqué.

**Mi primer intento (fracaso):** Pensé que el problema era que el driver
del touch ILITEK recargaba el firmware completo cada vez que se encendía
la pantalla. Hice un parche para saltar esa recarga. El resultado: el
touch no respondía los primeros ~300ms después de encender la pantalla.
Un desastre. Lo revertí inmediatamente.

**Solución real — Fix 1 (irq_wake):** Revisando el driver
(`techpack/xiaomi-sdm439/touchscreen/ITK9881H/ilitek_main.c`),
encontré que tenía `enable_irq_wake()` y `disable_irq_wake()` dentro
del bloque de gestos (`if (idev->gesture)`). Incluso con los gestos
desactivados desde Ajustes, esas funciones se ejecutaban y mantenían
la IRQ del touch como fuente de wakeup.

Las comenté. Ahora el touch no puede despertar el teléfono.

**Solución real — Fix 2 (orden de IRQ):** Cuando la pantalla se activa,
el proceso normal era:

1. El driver de pantalla (mdss) llama a `xiaomi_sdm439_ilitek_call_resume_work()`
2. Esa función habilita la IRQ del touch (`ilitek_plat_irq_enable()`)
3. Después programa una tarea para recargar el firmware
4. Pero la IRQ ya está activa, y el chip del touch está en un estado
   intermedio → genera eventos falsos de toque

La solución: mover `ilitek_plat_irq_enable()` desde la función de mdss
hacia adentro del `ilitek_resume_work_handler()`, que se ejecuta después
de que el firmware se termina de recargar. Así la IRQ solo se activa
cuando el touch está listo para funcionar.

**¿Después de todo esto se solucionó?** Parcialmente. El touch ya no
despierta el teléfono, pero el despertar a los ~4.5 segundos sigue
pasando si tenés activado Ambient Display o "Levantar para activar"
en Ajustes > Pantalla. Eso no es culpa del kernel — es SystemUI de
Android que pide el wake desde el Doze/Dream service.

Para que duerma del todo: desactivar "Pantalla ambiente" y
"Levantar para activar" en Ajustes.

---------------------------------------------------------------------------
Archivos importantes en este repositorio
---------------------------------------------------------------------------

| Archivo | Qué es |
|---------|--------|
| `vauxite.config` | La configuración del kernel |
| `build-aospa.sh` | Script para compilar de una |
| `BUILD.md` | Guía de compilación detallada |
| `arch/arm64/include/asm/kgdb.h` | Parcheado para Clang 19 |
| `arch/arm64/include/asm/stack_pointer.h` | Parcheado para Clang 19 |
| `arch/arm64/include/asm/vdso/gettimeofday.h` | Parcheado para Clang 19 |
| `techpack/.../ilitek_main.c` | Driver ILITEK con fixes de wake |

---------------------------------------------------------------------------
Nota final
---------------------------------------------------------------------------

Este kernel es el resultado de probar, equivocarme y corregir. Si estás
compilando para un SDM439, espero que te ahorre los errores que yo tuve.
Cada parche está documentado en los commits de la rama `vauxite`.

===================================================================
KernelSU-Next v3.2.0-legacy
===================================================================

Después de tener el kernel base compilando correctamente, agregué
soporte para KernelSU-Next. Esto da acceso root al teléfono sin
modificar las particiones system/vendor.

Elegí la rama `legacy` de KernelSU-Next porque los kernels 4.19
tienen kprobes inestables (se usa `main` para GKI 6.x y `next` para
no-GKI 5.10+). Los hooks manuales son más confiables y evitan
bootloops.

---------------------------------------------------------------------------
Integración paso a paso
---------------------------------------------------------------------------

**1. Clonar KernelSU-Next (rama legacy):**

```bash
git clone --depth=1 --branch=legacy \
    https://github.com/KernelSU-Next/KernelSU-Next.git
```

**2. Crear el symlink:**

```bash
ln -sf ../KernelSU-Next/kernel drivers/kernelsu
```

**3. Modificar drivers/Makefile (agregar al final):**

```makefile
obj-$(CONFIG_KSU) += kernelsu/
```

**4. Modificar drivers/Kconfig (agregar antes del endmenu):**

```kconfig
source "drivers/kernelsu/Kconfig"
```

**5. Insertar hooks manuales en 5 archivos del kernel:**

Cada hook se protege con `#ifdef CONFIG_KSU` para que no afecte
builds sin KernelSU.

| Archivo | Hook | Qué hace |
|---------|------|----------|
| `fs/exec.c` | `ksu_handle_execveat` | Intercepta ejecución de binarios (para dar su a procesos) |
| `fs/open.c` | `ksu_handle_faccessat` | Intercepta accesos a archivos (ocultar/proteger rutas) |
| `fs/read_write.c` | `ksu_handle_sys_read` | Intercepta lecturas de archivos (filtrado de contenido) |
| `fs/stat.c` | `ksu_handle_stat` | Intercepta consultas de estado de archivos (ocultar archivos) |
| `kernel/reboot.c` | `ksu_handle_sys_reboot` | Supercall — permite a `ksud` obtener el fd del driver |

**6. Activar en la configuración:**

```bash
scripts/config --file out/.config \
    --enable CONFIG_KSU \
    --enable CONFIG_KSU_MANUAL_HOOK
```

Nota: `CONFIG_KSU_MANUAL_HOOK` se auto-habilita cuando CONFIG_KPROBES
no está activo. No usar `CONFIG_KSU_KPROBES_HOOK` en kernels < 5.10.

**7. Parches automáticos del Kbuild:**

Al compilar con `CONFIG_KSU=y`, KernelSU-Next aplica parches
automáticos a:

| Archivo | Cambio |
|---------|--------|
| `fs/internal.h` | Declara `path_umount()` |
| `fs/namespace.c` | Añade `can_umount()` + `path_umount()` (desmontar puntos de root) |
| `include/linux/seccomp.h` | Añade `atomic_t filter_count` a `struct seccomp` |
| `security/selinux/*` | Introduce helpers `selinux_inode()` + `selinux_cred()` |

No requieren intervención manual — se aplican solos al compilar.

**8. Compilar (con KSU activado):**

```bash
./build-aospa.sh
```

El script ya tiene `--enable CONFIG_KSU` y `--enable CONFIG_KSU_MANUAL_HOOK`.
Si querés compilar a mano, agregá esos flags antes del `make`.

-----------------------------------------------------------------------
El bug de ksu_handle_sys_reboot (EBADF)
-----------------------------------------------------------------------

Este error me tuvo horas. KernelSU-Next no funcionaba. En la app de
KernelSU, al ejecutar `su`, solo aparecía:

```
Error: Bad file descriptor (os error 9)
```

En el log de Android (Bugs/logcat.txt línea 3486):
```
E KernelSU Next: ksud::cli: Error: Bad file descriptor (os error 9)
```

El reporte completo está en `Bugs/KernelSU_Next_bugreport_2026-06-04_18_21.tar.gz`.

**Cómo funciona la supercall:**

`ksud` llama al syscall `reboot()` con valores mágicos especiales:
`magic1 = 0xDEADBEEF`, `magic2 = 0xCAFEBABE`. El hook en
`kernel/reboot.c` detecta esos valores y, en vez de reiniciar,
escribe el file descriptor del driver de KSU en el cuarto argumento.
`ksud` recibe el fd y lo usa para comunicarse con el kernel.

**El error:**

El hook que incluía KernelSU-Next declaraba:

```c
extern int ksu_handle_sys_reboot(int *magic1, int *magic2,
                                  unsigned int *cmd, void __user **arg);
```

Pero la función real en `KernelSU-Next/kernel/supercall.c` espera
los valores directamente, NO punteros:

```c
int ksu_handle_sys_reboot(int magic1, int magic2,
                           unsigned int cmd, void __user *arg);
```

¿Qué pasaba? En lugar de pasar los valores mágicos `0xDEADBEEF` y
`0xCAFEBABE`, se estaban pasando las direcciones de stack donde
estaban guardados. La función recibía basura (los 32 bits bajos de
una dirección de stack), nunca reconocía los valores mágicos, y
`ksud` obtenía `EBADF` (Bad file descriptor).

**La solución:**

Cambiar la declaración y la llamada para pasar los argumentos por
valor, no por puntero:

```c
extern int ksu_handle_sys_reboot(int magic1, int magic2,
                                  unsigned int cmd, void __user *arg);

// En la llamada:
ksu_handle_sys_reboot(magic1, magic2, cmd, arg);
```

Después de este fix, el hook funciona correctamente y `ksud` recibe
el file descriptor del driver KSU.

-----------------------------------------------------------------------
Verificar que KernelSU funciona
-----------------------------------------------------------------------

Después de flashear el kernel y arrancar el teléfono:

```bash
adb shell su -c dmesg | grep KernelSU
```

Deberías ver:

```
KernelSU: newfstatat su->sh!
KernelSU: faccessat su->sh!
KernelSU: do_execveat_common su found
```

Si ves esos mensajes, KernelSU-Next está funcionando.

-----------------------------------------------------------------------
Archivos de bug reporting
-----------------------------------------------------------------------

La carpeta `Bugs/` contiene los reportes originales del momento
en que KernelSU no funcionaba (antes del fix):

| Archivo | Qué contiene |
|---------|-------------|
| `basic.txt` | Información del dispositivo y kernel |
| `logcat.txt` | Log completo de Android |
| `process.txt` | Procesos corriendo |
| `props.txt` | Propiedades del sistema |
| `KernelSU_Next_bugreport_2026-06-04_18_21.tar.gz` | Reporte de la app de KernelSU-Next |
| `dmesg.txt` | Kernel log |
| `mounts.txt` | Puntos de montaje |
| `modules.json` | Módulos cargados |
| `adb_details.txt` | Detalles de adb |
| `adb_tree.txt` | Árbol de procesos |
| `bootlog.tar.gz` | Log de boot |
| `pstore.tar.gz` | Pstore (crash logs) |
| `tombstones.tar.gz` | Tombstones (crashes de apps nativas) |
| `filesystems.txt` | Sistemas de archivos |
| `ksu_size.txt` | Tamaño de binarios KSU |

===========================================================================
8. Compilación LOLZ v29 — Mejoras al kernel
===========================================================================

Esta sección documenta el port de features del kernel LOLZ v29 (Jprime)
hacia AOSPA con KSU-Next. LOLZ es un kernel custom para SDM439 con
optimizaciones que no están en el AOSPA stock.

---------------------------------------------------------------------------
8a. Simple LMK (Simple Android Low Memory Killer)
---------------------------------------------------------------------------

Reemplaza el LMK stock de Android. Mata procesos en kernelspace usando
notificaciones de vmpressure, sin esperar a que lmkd en userspace reaccione.
Es más rápido, mata menos procesos priorizando por adj + tamaño, y reduce
el jank en dispositivos con 3-4 GB de RAM.

**Archivos portados:**

| Archivo | Origen (LOLZ) | Destino (AOSPA) |
|---------|---------------|------------------|
| simple_lmk.c | `drivers/android/simple_lmk.c` | `drivers/android/simple_lmk.c` |
| simple_lmk.h | `include/linux/simple_lmk.h` | `include/linux/simple_lmk.h` |
| task_struct field | `include/linux/sched.h:1517` | `include/linux/sched.h:1521` |
| fork.c hook | `kernel/fork.c:1049` | `kernel/fork.c:1067` |
| Kconfig | `drivers/android/Kconfig:83-114` | `drivers/android/Kconfig:57-88` |
| Makefile | `drivers/android/Makefile:7` | `drivers/android/Makefile:5` |

**Diferencias con el original:**

1. Dependencias Kconfig eliminadas. LOLZ tenía:
   ```
   depends on !ANDROID_LOW_MEMORY_KILLER && !MEMCG && !PSI
   ```
   AOSPA tiene `CONFIG_PSI=y` y `CONFIG_MEMCG=y`. Simple LMK no necesita
   PSI (usa vmpressure) ni memcg. Se dejó solo `!ANDROID_LOW_MEMORY_KILLER`.

2. `psi.c` no se usó. LOLZ incluye un stub de PSI para `/proc/pressure/`.
   AOSPA ya tiene PSI real del kernel, incluirlo causaría conflicto.

3. `simple_lmk_next` agregado a `struct task_struct` en `include/linux/sched.h`.

4. `simple_lmk_mm_freed()` llamado desde `__mmput()` en `kernel/fork.c`
   después de `exit_mmap()`.

**Errores durante el port:**
- `simple_lmk_next` no existía en task_struct → agregado manualmente
- PSI dependency conflict → eliminado `!PSI` del Kconfig
- MEMCG dependency conflict → eliminado `!MEMCG` del Kconfig
- olddefconfig descartaba las configs por las dependencias rotas →
  solucionado al eliminar las dependencias

---------------------------------------------------------------------------
8b. Devfreq Boost
---------------------------------------------------------------------------

Al tocar la pantalla, sube la frecuencia del bus DDR para reducir latencia
en la UI. También da un boost al desbloquear la pantalla (wake boost).
Funciona registrando un handler de input y un notifier de framebuffer.

**Archivos portados:**

| Archivo | Origen (LOLZ) | Destino (AOSPA) |
|---------|---------------|------------------|
| devfreq_boost.c | `drivers/devfreq/devfreq_boost.c` | `drivers/devfreq/devfreq_boost.c` |
| devfreq_boost.h | `include/linux/devfreq_boost.h` | `include/linux/devfreq_boost.h` |
| devfreq.h fields | `include/linux/devfreq.h:169-170` | `include/linux/devfreq.h:170-172` |
| devbw hook | `drivers/devfreq/devfreq_devbw.c:183-184` | `drivers/devfreq/devfreq_devbw.c:184-185` |
| Kconfig | `drivers/devfreq/Kconfig` | `drivers/devfreq/Kconfig:252-280` |
| Makefile | `drivers/devfreq/Makefile` | `drivers/devfreq/Makefile:29` |

**Diferencias con el original:** Ninguna. El código se copió sin cambios.
Solo se agregaron `is_boost_device` y `max_boost` al `struct devfreq` en
`include/linux/devfreq.h`.

**Errores durante el port:**
- `is_boost_device` / `max_boost` no existían en devfreq struct →
  agregados protegidos por `#ifdef CONFIG_DEVFREQ_BOOST`
- `asm/types.h` no encontrado durante build (error general del toolchain
  con `O=out`) → copiar headers generados al out/ directory

---------------------------------------------------------------------------
8c. BBR default TCP + CFQ Group IO
---------------------------------------------------------------------------

**BBR (Bottleneck Bandwidth and Round-trip):** Reemplaza CUBIC como
algoritmo de control de congestión TCP default. En LTE/4G donde hay
pérdida de paquetes, CUBIC reduce velocidad asumiendo congestión. BBR
mide el ancho de banda real y no se confunde. Mejora throughput y latencia
en conexiones móviles.

**CFQ Group IO Scheduling:** Activa planificación de I/O por cgroups.
Los procesos de foreground tienen prioridad sobre background al acceder
al almacenamiento. Reduce lag cuando hay escritura en segundo plano
(ej. actualización de apps mientras usás el teléfono).

**Config:**
```kconfig
CONFIG_DEFAULT_BBR=y
CONFIG_DEFAULT_TCP_CONG="bbr"
CONFIG_CFQ_GROUP_IOSCHED=y
```

**Errores:** Ninguno. Solo cambios de configuración.

---------------------------------------------------------------------------
8d. Features de LOLZ NO portadas
---------------------------------------------------------------------------

**CASS Scheduler** ❌
Planificador big.LITTLE alternativo. No se portó porque AOSPA ya tiene
WALT + EAS + schedutil que hacen un trabajo adecuado en SDM439. CASS
no convive bien con WALT y está poco testado en 4.19. Riesgo de bootloop.

**PELT Compatibility Layer** ❌
Capa para coexistencia WALT+PELT. No se portó porque WALT ya es suficiente,
y la capa de compatibilidad agrega complejidad con riesgo silencioso
(balanceo dañado sin síntomas obvios).

**IRQ Sbalance** ✅ Portado
Balancea las interrupciones entre núcleos para evitar micro-congelamientos.
Portado en commit `a2428dbb3`. Mejora la fluidez general del sistema.

**RT Softirq Aware Scheduling** ❌ Pendiente (recomendado)
Prioriza tareas RT (audio, input) cuando hay softirqs pendientes.
Mejora latencia de audio y touch en SDM439 donde el modem genera muchos
softirqs de red. Parche pequeño y localizado, falla seguro. Pendiente
para un futuro port.

**UCLAMP buckets=20** ❌
Aumenta granularidad de uclamp de 5 a 20 buckets. No se portó porque
Android no usa uclamp con granularidad fina. Sin beneficio real.

---------------------------------------------------------------------------
8e. Resumen final
---------------------------------------------------------------------------

| Feature | Portado | Recomiendo | Riesgo | Motivo |
|---------|---------|-----------|--------|--------|
| Simple LMK | ✅ Sí | ✅ | Bajo | Mejora gestión RAM en 3-4 GB |
| Devfreq Boost | ✅ Sí | ✅ | Bajo | UI más fluida al tocar/desbloquear |
| BBR default TCP | ✅ Sí | ✅ | Muy bajo | Mejor throughput en LTE |
| CFQ Group IO | ✅ Sí | ✅ | Muy bajo | Foreground no se traba con I/O background |
| CASS Scheduler | ❌ No | ❌ | Alto | Bootloop potencial, WALT ya cumple |
| PELT compat layer | ❌ No | ❌ | Medio-Alto | Complejidad sin beneficio, riesgo silencioso |
| IRQ Sbalance | ✅ Sí | ✅ | Bajo | Balancea IRQs entre núcleos, menos micro-lags |
| RT softirq aware | ❌ No (pendiente) | ✅ | Bajo | Mejora latencia audio/input en SDM439 |
| UCLAMP buckets=20 | ❌ No | ❌ | Muy bajo | Sin beneficio real en Android |

La rama `vauxite-Ksu-Next-Lolz-v29` tiene 5 features portadas de LOLZ.
La única pendiente que vale la pena es RT Softirq Aware Scheduling.

-----------------------------------------------------------------------------
8f. Cambios adicionales de LOLZ v29 — Clasificación por impacto/riesgo
-----------------------------------------------------------------------------

Esta sección analiza el resto de cambios que tiene LOLZ v29 y que podrían
aplicarse a AOSPA, clasificados por impacto real y riesgo de implementación.

**Ya aplicados (TIER 1 completado):**
- Schedutil rate limits (`SCHEDUTIL_UP_RATE_LIMIT=500`, `DOWN=1000`)
- Dead Code Elimination (`CONFIG_LD_DEAD_CODE_DATA_ELIMINATION=y`)
- CFQ Group IO (`CONFIG_CFQ_GROUP_IOSCHED=y`)
- IRQ Sbalance (`kernel/irq/sbalance.c` — portado en `a2428dbb3`)

🟢 **TIER 1 — Definitivamente vale la pena**

| Feature | Impacto | Riesgo | Esfuerzo | Por qué |
|---------|---------|--------|----------|---------|
| Schedutil rate limits | 🔥 Alto | 🟢 Muy bajo | 1 línea config | ✅ Ya aplicado. UP=500μs vs stock >5000μs. El CPU responde más rápido |
| Simple LMK | 🔥 Alto | 🟡 Medio | 3-5 archivos | ✅ Ya aplicado. Mejor gestión RAM en 3-4 GB |
| Dead Code Elimination | 🟡 Medio | 🟢 Muy bajo | 1 línea config | ✅ Ya aplicado. Kernel ~15-20% más pequeño |
| CFQ Group IO | 🔥 Alto | 🟢 Muy bajo | 1 línea config | ✅ Ya aplicado. Foreground no se traba con I/O background |

🟡 **TIER 2 — Vale la pena, pendiente de aplicar**

| Feature | Impacto | Riesgo | Esfuerzo | Archivos involucrados |
|---------|---------|--------|----------|----------------------|
| PSTORE (RAM+console+pmsg) | 🟢 Bajo (perf) 🔥 (debug) | 🟢 Muy bajo | Config | `CONFIG_PSTORE_RAM`, `_CONSOLE`, `_PMSG` |
| EROFS kthread + HIPRI | 🟡 Medio | 🟢 Bajo | Config | `CONFIG_EROFS_FS_PCPU_KTHREAD`, `_HIPRI` |
| Extra crypto (ChaCha20, CMAC, CTR, XCBC) | 🟢 Bajo | 🟢 Muy bajo | Config | `CONFIG_CRYPTO_CHACHA20POLY1305`, `_CMAC`, etc. |
| LIRC / RC Core | 🟢 Bajo (IR) | 🟢 Muy bajo | Config | `CONFIG_LIRC`, `CONFIG_RC_CORE`, `CONFIG_RC_DECODERS` |
| Backlight KTD3136 + TI LMU | 🟡 Medio (brillo) | 🟢 Bajo | Config | `CONFIG_BACKLIGHT_KTD3136_MI439`, `CONFIG_MFD_TI_LMU_MI439` |
| Fingerprint (FPC + Goodix) | 🟢 Bajo | 🟢 Muy bajo | Config | `CONFIG_FPR_FPC_MI439`, `CONFIG_FINGERPRINT_GOODIX_GF3208` |
| Incrementar UCLAMP buckets | 🟢 Bajo | 🟢 Bajo | Config | `CONFIG_UCLAMP_BUCKETS_COUNT=20` |

🔵 **TIER 3 — Poco impacto, esfuerzo bajo (opcionales)**

| Feature | Impacto | Riesgo | Esfuerzo |
|---------|---------|--------|----------|
| `CONFIG_TRACE_GPU_MEM` | 🟢 Bajo (debug GPU) | 🟢 Muy bajo | Config |
| `CONFIG_GKI_HIDDEN_GPU_CONFIGS` | 🟢 Bajo | 🟢 Muy bajo | Config |
| Initramfs compresión LZMA/XZ | 🟢 Bajo | 🟢 Muy bajo | Config |
| `CONFIG_SONY_FF` (control PS) | 🟢 Bajo | 🟢 Muy bajo | Config |
| `CONFIG_COMPAT_VDSO` | 🟢 Bajo | 🟢 Muy bajo | Config |

🔴 **TIER 4 — NO recomendado**

| Feature | Riesgo | Razón |
|---------|--------|-------|
| ⚠️ Fast Charge Forzado (`fastchg.h`) | 🔴 ALTO | Puede dañar puerto USB al forzar corriente sin negociación correcta |
| ⚠️ CASS Scheduler | 🔴 ALTO | Cambiar planificador de tareas completo. Inestable, bootloop potencial |
| ⚠️ CPU Input Boost (LOLZ custom) | 🔴 Innecesario | AOSPA ya tiene `CONFIG_CPU_BOOST=y` (Qualcomm stock). Agregar otro encima conflictúa |
| ⚠️ PELT Compatibility Layer | 🔴 Medio-Alto | Complejidad extra, riesgo silencioso de balanceo dañado |

-----------------------------------------------------------------------------
8g. Qué más podríamos aplicar
-----------------------------------------------------------------------------

Orden recomendado para los próximos ports desde LOLZ:

```
1. PSTORE                → CONFIG_PSTORE_RAM      (logs de crash para debuggear)
2. EROFS kthread+HIPRI   → CONFIG_EROFS_FS_PCPU_* (mejor I/O EROFS)
3. Extra crypto          → CONFIG_CRYPTO_*        (algoritmos adicionales)
4. LIRC / RC Core        → CONFIG_LIRC            (control remoto IR)
5. Backlight KTD3136     → CONFIG_BACKLIGHT_*      (mejor control brillo)
6. Fingerprint           → CONFIG_FPR_FPC_*, GOODIX (lectores huella)
7. UCLAMP buckets=20     → CONFIG_UCLAMP_BUCKETS_COUNT
8. Trace GPU + GKI GPU   → CONFIG_TRACE_GPU_MEM, GKI_HIDDEN_GPU_CONFIGS
9. Opcionales           → sony_ff, compat_vdso, compresión initramfs
```

De estos, **PSTORE** es el más útil para debugging futuros (logs de crash).
**IRQ Sbalance** ya fue portado (commit `a2428dbb3`).

------------------------------------------------------------------------------
8h. Solución de problemas: Revertir features
------------------------------------------------------------------------------

Si una feature funciona mal o causa problemas (bootloop, lag, etc.), podés
volver atrás revirtiendo los commits correspondientes. Cada feature está
en su propio commit, así que podés elegir cuáles mantener.

**Resumen de commits por feature:**

| Feature | Commit | Prioridad |
|---------|--------|-----------|
| Simple LMK | `25f656cd7` | 🔥 Alta — mejora RAM crítica |
| Devfreq Boost | `1c7182701` | 🟡 Media — UI más fluida |
| IRQ Sbalance | `a2428dbb3` | 🟡 Media — menos micro-lags |
| BBR TCP + CFQ IO | `10917f0a2` | 🟢 Baja — útil pero prescindible |
| lolz-compilacion docs | `59d6936a7` | 📄 Solo documentación |
| Tier 1-4 classification | `20dd79a06` | 📄 Solo documentación |
| README section 8 | `9dff6bf01` | 📄 Solo documentación |

**Cómo revertir una feature específica:**

```bash
# Ejemplo: revertir BBR+CFQ (el más seguro de sacar si hay problemas)
git revert --no-edit 10917f0a2

# Ejemplo: revertir Devfreq Boost
git revert --no-edit 1c7182701

# Ejemplo: revertir Simple LMK (último recurso)
git revert --no-edit 25f656cd7

# Si necesitás sacar TODO lo de LOLZ de una:
git revert --no-edit 20dd79a06 9dff6bf01 59d6936a7 10917f0a2 1e01a69b8 \
  1c7182701 5a866574d 25f656cd7 3578c1883
```

> **Consejo:** No revertís el kernel base, solo las features. Si revertís
> Simple LMK, el kernel vuelve a usar el LMK stock de Android. Si revertís
> BBR, vuelve a CUBIC. No perdés ninguna funcionalidad del kernel AOSPA
> original.

**Orden recomendado para sacar features (de menos a más importante):**

1. **BBR+CFQ** (`10917f0a2`) — Perdés mejor throughput LTE y prioridad I/O,
   pero el teléfono funciona igual que antes.
2. **Devfreq Boost** (`1c7182701`) — Perdés boost al tocar la pantalla,
   la UI se siente un poco menos fluida.
3. **IRQ Sbalance** (`a2428dbb3`) — Perdés balanceo de IRQs, pueden
   aparecer micro-lags en escenarios de I/O intensiva.
4. **Simple LMK** (`25f656cd7`) — Perdés la mejor gestión de RAM.
   Si tenés 4 GB y no notás lags, es el que más impacto tiene.

---------------------------------------------------------------------------
8i. NetHunter
---------------------------------------------------------------------------

NetHunter (Kali NetHunter) convierte el teléfono en una plataforma de
pentesting. Necesita drivers específicos en el kernel: monitor mode en
WiFi, HID attacks, USB gadget, RNDIS, etc.

**Todos los cambios fueron en `vauxite.config`, no en código fuente**
(excepto el fix de NFS para Clang 19). Todos los drivers van como `=y`
(built-in), no `=m` (módulo).

**WiFi USB externo:**
```
CONFIG_MT7601U=y
CONFIG_USB_RTL8150=y
CONFIG_USB_LAN78XX=y
```

**MAC80211:**
```
CONFIG_MAC80211=y
CONFIG_MAC80211_LEDS=y
CONFIG_MAC80211_MESH=y
```

**Bluetooth (HCI USB):**
```
CONFIG_BT_HCIBTUSB=y
CONFIG_BT_HCIBTUSB_BCM=y
CONFIG_BT_HCIBTUSB_RTL=y
```

**USB Gadget (HID attacks, RNDIS):**
```
CONFIG_USB_GADGET=y
CONFIG_USB_G_HID=y
CONFIG_USB_ETH=y
CONFIG_USB_GADGETFS=y
CONFIG_USB_CONFIGFS=y
CONFIG_USB_CONFIGFS_RNDIS=y
CONFIG_USB_CONFIGFS_HID=y
CONFIG_USB_CONFIGFS_ECM=y
CONFIG_USB_CONFIGFS_EEM=y
```

**Serial / USB-to-serial (consolas, HackRF, SDR):**
```
CONFIG_USB_SERIAL=y
CONFIG_USB_SERIAL_CP210X=y
CONFIG_USB_SERIAL_FTDI_SIO=y
CONFIG_USB_SERIAL_PL2303=y
CONFIG_USB_SERIAL_CH341=y
```

**HIDRAW (HID attacks de NetHunter):**
```
CONFIG_HIDRAW=y
```

**RNDIS (USB tethering):**
```
CONFIG_USB_NET_RNDIS_HOST=y
```

**NFS (Network File System) — para montar remotamente:**
```
CONFIG_NFS_FS=y
CONFIG_NFS_V4=y
CONFIG_NFS_V4_1=y
CONFIG_NFS_V4_2=y
CONFIG_ROOT_NFS=y
```

**Network diagnostics:**
```
CONFIG_NETLINK_DIAG=y
CONFIG_VSOCKETS=y
```

**Commits:**
- `10f162124` — Add NetHunter kernel configs (MT7601U, BT, USB gadget, MAC80211, NFS, HIDRAW, serial)
- `2e6d38eaf` — Add missing NetHunter configs: NFS, NETLINK_DIAG, VSOCKETS
- `a3bb1aae3` — nfs: Fix Clang 19 build (readpage_async_filler void pointer)

---------------------------------------------------------------------------
9. Correcciones de suspensión y wake-up
---------------------------------------------------------------------------

El kernel tenía problemas para mantener el estado de suspensión (deep sleep).
El teléfono se despertaba constantemente por varios subsistemas, causando
drenaje de batería en reposo. Se identificaron y corrigieron tres problemas:

**9a. WCNSS wakeup loop** (`6da42f7e8`)
El driver WCNSS (WiFi/Bluetooth) mantenía un bucle infinito de
suspend/resume: al entrar en suspensión, el módem despertaba al AP,
que al procesar la interrupción volvía a suspender, y el módem lo
despertaba inmediatamente otra vez.

**Fix:** Se corrigió la lógica de wakeup en el driver WCNSS para evitar
el bucle. El AP ahora ignora wakeups espurios del WCNSS cuando está en
suspensión, rompiendo el ciclo.

**9b. SPS BAM wakeup y MPM misconfigured IRQ** (`4fa31c6b1`)
Tres problemas en un commit:

1. **SPS BAM** (Shared memory transport): El driver BAM mantenía el
   dispositivo despierto porque su gestión de wakeup era incorrecta.
   Se corrigió para que libere correctamente el wakeup source al terminar
   la transferencia de datos.

2. **MPM IRQ misconfigured** (MSM Power Manager): Una interrupción del
   MPM estaba configurada incorrectamente como wakeup source, causando
   que cualquier actividad en el periférico correspondiente despertara
   el AP aunque no debiera. Se reconfiguró el tipo de IRQ.

3. **WCNSS suspend abort**: Cuando WCNSS entraba en suspensión y recibía
   un evento de red, abortaba la suspensión en lugar de manejarlo como
   un wakeup normal. Se corrigió para que el evento sea tratado como
   wakeup en lugar de abortar la suspensión.

**Resultado:** El teléfono ahora mantiene deep sleep correctamente.
Antes de los fixes, el tiempo en suspensión era ~30-40% del tiempo total
(se la pasaba despertando y volviendo a dormir). Después, supera el 90%
en deep sleep durante la noche.

**Commits:**
- `6da42f7e8` — Fix: Prevent WCNSS wakeup loop
- `4fa31c6b1` — Fixes: SPS BAM wakeup, MPM misconfigured IRQ, WCNSS suspend abort
