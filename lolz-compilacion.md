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

# BBR TCP + CFQ Group IO
CONFIG_DEFAULT_BBR=y
CONFIG_DEFAULT_TCP_CONG="bbr"
CONFIG_CFG_GROUP_IOSCHED=y
```

---

## Features de LOLZ NO portadas — Análisis

Después de implementar Simple LMK, Devfreq Boost, BBR default y CFQ Group
IO, quedan 4 features de LOLZ que decidí no portar. Este es el análisis
técnico de cada una.

---

### CASS Scheduler (Capacity-Aware Symmetric Scheduling)

**Archivos involucrados:**
- `kernel/sched/cass.c` — implementación completa del planificador
- `kernel/sched/cass_rt.h` — header para RT tasks
- `kernel/sched/Makefile` — añadir objeto de compilación
- `kernel/sched/Kconfig` — añadir `CONFIG_SCHED_CASS`

**Qué hace:**
CASS reemplaza las decisiones de balanceo de carga del scheduler estándar.
Entiende la asimetría big.LITTLE (4x Cortex-A75 + 4x Cortex-A55 en SDM439)
y coloca tareas según su perfil de carga: las pesadas (compilación, gaming)
en los núcleos big, las livianas (idle, servicios) en los LITTLE.

**¿Por qué NO lo porté?**

1. **El scheduler 4.19 ya tiene WALT + EAS + schedutil.** AOSPA usa WALT
   (`CONFIG_SCHED_WALT=y`) que está específicamente diseñado para cargas de
   trabajo móviles. WALT mide ventanas de tiempo en vez de promedios
   decadentes (PELT), lo que lo hace más preciso para ráfagas de UI táctil
   y escenarios de screen-on/screen-off.

2. **CASS no convive bien con WALT.** Ambos modifican las mismas funciones
   de balanceo (`select_task_rq`, `find_idlest_group`, etc.). CASS espera
   ciertas estructuras de datos que pueden no estar presentes o tener
   semántica diferente con WALT activo. El resultado es impredecible.

3. **Poco testado en SDM439.** CASS se usa principalmente en Pixel/Qualcomm
   con kernels 5.4+. En SDM439 con 4.19 el código es casi desconocido. Cada
   bug en el scheduler significa bootloop o comportamiento errático.

4. **Beneficio marginal.** En uso diario (WhatsApp, Instagram, Chrome,
   YouTube), WALT + schedutil + los governors de devfreq actuales ya hacen
   un trabajo adecuado distribuyendo carga entre big y LITTLE. La diferencia
   con CASS sería imperceptible.

**Riesgo:** 🔴 Alto. Cualquier error en el port causa bootloop. Debuggear
un scheduler que no arranca requiere habilitar earlyprintk y pasar horas con
logs de puerto serie. No vale la pena.

**Recomendación:** ❌ NO portar.

---

### PELT Compatibility Layer

**Archivos involucrados:**
- Parches en `kernel/sched/` para hacer coexistir WALT y PELT
- Config: `CONFIG_PELT_COMPATIBILITY_LAYER=y`

**Qué hace:**
Permite tener ambos sistemas de medición de carga activos al mismo tiempo.
WALT (usado por schedutil para decisiones de frecuencia) y PELT (el
Per-Entity Load Tracking estándar de Linux, usado por el load balancer).
La capa de compatibilidad traduce métricas entre uno y otro para que ambos
subsistemas funcionen sin pisarse.

**¿Por qué NO lo porté?**

1. **WALT ya es suficiente.** AOSPA tiene WALT funcional que alimenta a
   schedutil. El governor de frecuencia funciona bien. PELT no agrega nada
   que WALT no esté dando ya.

2. **Complejidad añadida.** La capa de compatibilidad no es un archivo
   chico — son múltiples parches que modifican el core del scheduler.
   Cada parche puede tener efectos secundarios en el balanceo de carga,
   la migración de tareas, y la frecuencia de CPU.

3. **Riesgo silencioso.** Si la capa de compatibilidad tiene un bug, el
   kernel arranca, el teléfono funciona... pero el balanceo de carga está
   dañado. Los síntomas aparecen después: batería que dura menos, el
   teléfono se calienta más, la UI tiene micro-lags. Son difíciles de
   diagnosticar porque no hay crash, solo degradación gradual.

4. **Sin beneficio tangible.** No hay una métrica que mejore para el
   usuario final. Los benchmarks sintéticos pueden mostrar números
   ligeramente distintos, pero en uso real no se nota.

**Riesgo:** 🟡 Medio-Alto. El kernel arranca, pero el balanceo puede
estar dañado sin síntomas obvios. Díficil de diagnosticar.

**Recomendación:** ❌ NO portar.

---

### RT Softirq Aware Scheduling

**Archivos involucrados:**
- Parches en `kernel/sched/` para priorizar tareas RT cuando hay softirqs
  pendientes (IRQ de software como NET_RX, NET_TX, TASKLET, SCHED)
- Config: `CONFIG_RT_SOFTIRQ_AWARE_SCHED=y`

**Qué hace:**
Normalmente, cuando el kernel tiene softirqs pendientes (ej. una ráfaga de
paquetes de red), cualquier tarea puede ejecutarse, incluso si tiene baja
prioridad. Esto retrasa las tareas de tiempo real como audio (el thread
de audio HAL) o input (el handler táctil). Con esta feature, las tareas RT
tienen prioridad cuando hay softirqs acumulados, asegurando que el audio
no tenga pops/clicks y el touch no tenga latencia extra.

**¿Por qué SÍ recomiendo portarlo? (pero no lo hice aún)**

1. **Ataqués un problema real.** En SDM439, el modem comparte la CPU y
   genera muchos softirqs de red. Cuando hay tráfico de red pesado, los
   softirqs NET_RX/NET_TX se acumulan y retrasan tareas RT como audio y
   touch. Es un problema documentado en dispositivos Qualcomm 4.19.

2. **Parche localizado.** No reemplaza el scheduler — solo modifica la
   lógica de selección de tareas cuando hay softirqs pendientes. Son
   cambios pequeños en `kernel/sched/core.c` y `kernel/sched/rt.c`.

3. **Falla seguro.** El peor caso si el parche tiene un bug es que las
   tareas RT no tengan prioridad extra (no hay efecto). El kernel arranca,
   el teléfono funciona, solo no obtiene la mejora. No hay bootloop ni
   degradación silenciosa.

4. **Código probado.** Estos parches existen desde 4.14 en kernels de
   Qualcomm y Google. Están bien revisados y son estables.

**Riesgo:** 🟢 Bajo. Parche pequeño, reversible, falla seguro.

**Código de ejemplo del parche (conceptual):**

```c
/* En el scheduler, cuando hay softirqs pendientes y la tarea actual
 * no es RT, dar preferencia a tareas RT para que limpien los softirqs */
static inline bool rt_softirq_pending(void)
{
    return local_softirq_pending() & RT_SOFTIRQ_MASK;
}
```

**Recomendación:** ✅ Recomendado. Pendiente para un próximo port.

---

### UCLAMP buckets=20

**Archivos involucrados:**
- `init/Kconfig` — cambiar `CONFIG_UCLAMP_BUCKETS_COUNT` de 5 a 20
- Verificar que `kernel/sched/uclamp.c` soporte más buckets sin overflow

**Qué hace:**
`uclamp` permite limitar la utilización mínima/máxima de una tarea
(util_clamp_min / util_clamp_max). Los buckets agrupan tareas con valores
de clamp similares para eficiencia. Con 5 buckets, cada bucket cubre 20
puntos porcentuales. Con 20 buckets, cada bucket cubre 5 puntos. Mayor
granularidad = control más fino.

**¿Por qué NO lo porté?**

1. **Android no usa uclamp con granularidad fina.** Android asigna valores
   de clamp en pasos grandes (background=10%, foreground=50%, top-app=90%).
   Con 5 buckets ya alcanza para esos valores. 20 buckets no cambia nada.

2. **Sin efecto en el usuario.** Aunque aumentes los buckets, las apps no
   van a comportarse distinto. Android no expone uclamp a las apps ni
   permite configurarlo por proceso de forma dinámica.

3. **Requiere verificar código.** Aumentar a 20 buckets puede causar
   problemas de memoria o rendimiento si el código de uclamp tiene
   arrays de tamaño fijo basados en `CONFIG_UCLAMP_BUCKETS_COUNT`.
   Habría que revisar todas las referencias para asegurar que no haya
   buffer overflows.

**Riesgo:** 🟢 Muy bajo. Pero tampoco da beneficio.

**Recomendación:** ❌ NO portar. Esfuerzo no justificado.

---

## Resumen final

| Feature | Portado | Recomiendo | Riesgo | Motivo |
|---------|---------|-----------|--------|--------|
| Simple LMK | ✅ Sí | ✅ | Bajo | Mejora gestión RAM en 3-4 GB |
| Devfreq Boost | ✅ Sí | ✅ | Bajo | UI más fluida al tocar/desbloquear |
| BBR default TCP | ✅ Sí | ✅ | Muy bajo | Mejor throughput en LTE |
| CFQ Group IO | ✅ Sí | ✅ | Muy bajo | Foreground no se traba con I/O background |
| CASS Scheduler | ❌ No | ❌ | Alto | Bootloop potencial, WALT ya cumple |
| PELT compat layer | ❌ No | ❌ | Medio-Alto | Complejidad sin beneficio, riesgo silencioso |
| RT softirq aware | ❌ No (pendiente) | ✅ | Bajo | Mejora latencia audio/input en SDM439 |
| UCLAMP buckets=20 | ❌ No | ❌ | Muy bajo | Sin beneficio real en Android |

La rama `vauxite-Ksu-Next-Lolz-v29` queda con 4 features portadas de LOLZ
(Simple LMK, Devfreq Boost, BBR TCP default, CFQ Group IO). La única
feature pendiente que vale la pena es RT Softirq Aware Scheduling, que
puede portarse en el futuro si se desea mejorar latencia de audio y touch.
