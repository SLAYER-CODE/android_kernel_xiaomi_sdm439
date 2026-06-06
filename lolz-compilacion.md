# Bitácora de portabilidad: LOLZ v29 → AOSPA KSU-Next

## Simple LMK (Simple Android Low Memory Killer)

### Qué es
Reemplaza el LMK stock de Android. Mata procesos en kernelspace usando
notificaciones de vmpressure, sin esperar a que lmkd en userspace reaccione.
Es más rápido, mata menos procesos priorizando por adj + tamaño, y reduce
el jank en dispositivos con 3-4 GB de RAM.

### Archivos portados

| Archivo | Origen (LOLZ) | Destino (AOSPA) |
|---------|---------------|------------------|
| simple_lmk.c | `drivers/android/simple_lmk.c` | `drivers/android/simple_lmk.c` |
| simple_lmk.h | `include/linux/simple_lmk.h` | `include/linux/simple_lmk.h` |
| task_struct field | `include/linux/sched.h:1517` | `include/linux/sched.h:1521` |
| fork.c hook | `kernel/fork.c:1049` | `kernel/fork.c:1067` |
| Kconfig | `drivers/android/Kconfig:83-114` | `drivers/android/Kconfig:57-88` |
| Makefile | `drivers/android/Makefile:7` | `drivers/android/Makefile:5` |

### Diferencias con el original

**1. Dependencias Kconfig eliminadas:**

LOLZ original:
```kconfig
depends on !ANDROID_LOW_MEMORY_KILLER && !MEMCG && !PSI
```

AOSPA:
```kconfig
depends on !ANDROID_LOW_MEMORY_KILLER
```

Razón: AOSPA tiene `CONFIG_PSI=y` (el PSI real del kernel,
`kernel/sched/psi.c`) y `CONFIG_MEMCG=y` (cgroups de memoria de Android).
Simple LMK no necesita PSI — usa vmpressure para detectar presión de memoria.
Tampoco necesita memcg — no interactúa con cgroups.

**2. psi.c no se usó:**

LOLZ incluye `drivers/android/psi.c` que crea archivos `/proc/pressure/`
stubs (siempre devuelven 0). Como AOSPA ya tiene `CONFIG_PSI=y` con el PSI
real del kernel, esos archivos ya existen con datos reales. Incluir el stub
causaría conflicto de proc files repetidos. Se eliminó del Makefile.

**3. simple_lmk_next en task_struct:**

Se agregó el puntero `simple_lmk_next` al final del `task_struct` (antes de
`randomized_struct_fields_end`), protegido por `#ifdef CONFIG_ANDROID_SIMPLE_LMK`.
Esto permite que Simple LMK enlace víctimas en buckets por adj.

**4. simple_lmk_mm_freed hook:**

Se agregó la llamada `simple_lmk_mm_freed(mm);` en `kernel/fork.c` después de
`exit_mmap(mm);` dentro de `__mmput()`, protegida por el header stub
`include/linux/simple_lmk.h` que es no-op si no está configurado.

### Errores durante el port

**Error 1: simple_lmk_next no existe en task_struct**
```
error: 'struct task_struct' has no member named 'simple_lmk_next'
```
Solución: agregar el campo manualmente en `include/linux/sched.h`.

**Error 2: PSI dependency conflict**
Simple LMK no compilaba porque su Kconfig tenía `depends on !PSI` y AOSPA
tiene `CONFIG_PSI=y`. Solución: eliminar `!PSI` de la dependencia.

**Error 3: MEMCG dependency conflict**
Similar al anterior: AOSPA tiene `CONFIG_MEMCG=y`. Solución: eliminar `!MEMCG`.

**Error 4: olddefconfig descartaba Simple LMK**
Al correr `olddefconfig`, las líneas `CONFIG_ANDROID_SIMPLE_LMK*` se borraban
por las dependencias `!MEMCG && !PSI`. Una vez eliminadas las dependencias,
`olddefconfig` mantuvo las configs.

---

## Devfreq Boost

### Qué es
Al tocar la pantalla, sube la frecuencia del bus DDR para reducir latencia
en la UI. También da un boost al desbloquear la pantalla (wake boost).
Funciona registrando un handler de input y un notifier de framebuffer.

### Archivos portados

| Archivo | Origen (LOLZ) | Destino (AOSPA) |
|---------|---------------|------------------|
| devfreq_boost.c | `drivers/devfreq/devfreq_boost.c` | `drivers/devfreq/devfreq_boost.c` |
| devfreq_boost.h | `include/linux/devfreq_boost.h` | `include/linux/devfreq_boost.h` |
| devfreq.h fields | `include/linux/devfreq.h:169-170` | `include/linux/devfreq.h:170-172` |
| devbw hook | `drivers/devfreq/devfreq_devbw.c:183-184` | `drivers/devfreq/devfreq_devbw.c:184-185` |
| Kconfig | `drivers/devfreq/Kconfig` | `drivers/devfreq/Kconfig:252-280` |
| Makefile | `drivers/devfreq/Makefile` | `drivers/devfreq/Makefile:29` |

### Diferencias con el original

**1. Sin cambios en el código fuente.**

A diferencia de Simple LMK, Devfreq Boost no requirió modificar el código
original. Los hooks necesarios estaban disponibles:
- `fb_register_client()` — existe en AOSPA via `include/linux/fb.h`
- `input_register_handler()` — API estándar del kernel
- `update_devfreq()` — existe en `drivers/devfreq/governor.h`
- `struct devfreq` — solo se agregaron 2 campos booleanos

El único cambio estructural fue agregar `is_boost_device` y `max_boost` al
`struct devfreq` en `include/linux/devfreq.h`.

### Errores durante el port

**Error 1: is_boost_device / max_boost no existen**
```
error: 'struct devfreq' has no member named 'is_boost_device'
```
Los campos son necesarios para que el boost driver marque dispositivos y
controle el estado de max boost. Se agregaron protegidos por
`#ifdef CONFIG_DEVFREQ_BOOST`.

**Error 2: asm/types.h no encontrado (build general)**

Este error no es de Devfreq Boost específicamente, sino del build system
al usar `O=out`:

```
../include/uapi/linux/types.h:5:10: fatal error: 'asm/types.h' file not found
```

Ocurre porque `scripts/mod/devicetable-offsets.c` necesita
`arch/arm64/include/generated/uapi/asm/types.h` que se genera durante el
build, pero el HOSTCC falla antes de que se genere. Solución: copiar los
headers generados del source tree (`arch/arm64/include/generated/`) al
`out/` directory antes del build completo.

Esto es una peculiaridad del toolchain y la configuración O=out en este
kernel en particular.

---

## Resumen de configs añadidas

```kconfig
# Simple LMK
CONFIG_ANDROID_SIMPLE_LMK=y
CONFIG_ANDROID_SIMPLE_LMK_MINFREE=32
CONFIG_ANDROID_SIMPLE_LMK_TIMEOUT_MSEC=100

# Devfreq Boost
CONFIG_DEVFREQ_BOOST=y
CONFIG_DEVFREQ_INPUT_BOOST_DURATION_MS=64
CONFIG_DEVFREQ_MSM_CPU_DDR_BW_BOOST_FREQ=4248
CONFIG_DEVFREQ_WAKE_BOOST_DURATION_MS=300
```
