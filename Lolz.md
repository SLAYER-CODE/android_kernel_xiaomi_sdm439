# Comparativa: AOSPA Kernel vs LOLZ Kernel v29

## Información General

| Propiedad | AOSPA Kernel | LOLZ Kernel v29 |
|---|---|---|
| **Base** | Linux 4.19.325 | Linux 4.19.325 |
| **Rama base** | `vauxite-Ksu-Next-Nethunter` | `v29` / `tz-disable` |
| **Branch objetivo** | `vauxite-Ksu-Next-Lolz-v29` | — |
| **Compilador** | Clang 19.0.1 | Clang 19.0.1 |
| **Dispositivo** | Redmi 8A (olivelite) / SDM439 | Redmi 8/8A (olive/pine) / SDM439 |
| **KernelSU** | KernelSU-Next v3.2.0-legacy | KernelSU (KSU) |
| **NetHunter** | Sí (configurado) | No |

---

## Features YA presentes en ambos

No requieren portabilidad:

- ✅ **WALT Scheduler** (`CONFIG_SCHED_WALT=y`)
- ✅ **WireGuard** (`drivers/net/wireguard/`)
- ✅ **EROFS, exFAT, NTFS** (sistemas de archivos modernos)
- ✅ **IR Blaster** (`CONFIG_IR_SPI_MI439=y`)
- ✅ **Device Tree** (`arch/arm64/boot/dts/xiaomi-sdm439/`)
- ✅ **schedutil governor** como default
- ✅ **UCLAMP** (parcial, solo en LOLZ está completo con buckets=20 y assist)
- ✅ **Drivers táctiles**: Focaltech, Goodix, Novatek, ILITEK
- ✅ **Prima/Pronto WLAN** (WCNSS)
- ✅ **Audio amplifiers** AW87329, AW87519

---

## Features en LOLZ que NO están en AOSPA

### 1. Simple LMK (ALTO IMPACTO — FÁCIL)

**Archivos a portar:**
- `drivers/android/simple_lmk.c` — Driver completo
- `drivers/android/psi.c` — Pressure Stall Information monitoring (necesario para Simple LMK)
- `drivers/android/Kconfig` — Añadir entradas `CONFIG_ANDROID_SIMPLE_LMK`
- `drivers/android/Makefile` — Añadir objetos de compilación
- `include/linux/psi.h` — Header PSI (si no existe)
- `kernel/sched/psi.c` — Backend PSI (si no existe)

**Config:**
```kconfig
CONFIG_ANDROID_SIMPLE_LMK=y
CONFIG_ANDROID_SIMPLE_LMK_MINFREE=32
CONFIG_ANDROID_SIMPLE_LMK_TIMEOUT_MSEC=100
# Deshabilitar LMK stock
CONFIG_ANDROID_LOW_MEMORY_KILLER=n
```

**Beneficio:** Reemplaza el LMK stock de Android. Es más rápido, liviano, y reduce el jank al matar procesos de forma más inteligente. La diferencia en gestión de memoria es notable.

---

### 2. Devfreq Boost (ALTO IMPACTO — FÁCIL)

**Archivos a portar:**
- `drivers/devfreq/devfreq_boost.c` — Boost de frecuencia DDR
- `include/linux/devfreq_boost.h` — Header
- `drivers/devfreq/Kconfig` — Añadir `CONFIG_DEVFREQ_BOOST`
- `drivers/devfreq/Makefile` — Añadir `obj-$(CONFIG_DEVFREQ_BOOST) += devfreq_boost.o`
- `drivers/video/fbdev/msm/mdss_fb.c` — Añadir hook `devfreq_boost_kick(DEVFREQ_MSM_CPU_DDR_BW)` en la actualización de pantalla
- `drivers/devfreq/devfreq_devbw.c` — Añadir `devfreq_register_boost_device(DEVFREQ_MSM_CPU_DDR_BW, d->df)`

**Config:**
```kconfig
CONFIG_DEVFREQ_BOOST=y
CONFIG_DEVFREQ_INPUT_BOOST_DURATION_MS=64
CONFIG_DEVFREQ_MSM_CPU_DDR_BW_BOOST_FREQ=4248
CONFIG_DEVFREQ_WAKE_BOOST_DURATION_MS=300
```

**Beneficio:** Al tocar la pantalla, sube la frecuencia del bus DDR para reducir latencia. La UI se siente más fluida y responde más rápido.

---

### 3. BBR como TCP default (BAJO ESFUERZO)

**Solo config:**
```kconfig
CONFIG_DEFAULT_BBR=y
CONFIG_DEFAULT_TCP_CONG="bbr"
```

**Beneficio:** BBR (Bottleneck Bandwidth and Round-trip) maneja mejor conexiones móviles con pérdida de paquetes vs Cubic. Mejora velocidad de descarga y latencia en LTE/4G.

---

### 4. CFQ Group IO Scheduling (BAJO ESFUERZO)

**Solo config:**
```kconfig
CONFIG_CFQ_GROUP_IOSCHED=y
```

**Beneficio:** Mejor gestión de I/O entre grupos de control (cgroups). Reduce la interferencia entre procesos de foreground y background al acceder al almacenamiento.

---

### 5. CASS Scheduler (MEDIO IMPACTO — ESFUERZO MODERADO)

**Archivos a portar:**
- `kernel/sched/cass.c` — Capacity-Aware Symmetric Scheduling
- `kernel/sched/cass_rt.h` — Header RT para CASS
- `kernel/sched/Makefile` — Añadir objetos
- `kernel/sched/Kconfig` — Añadir `CONFIG_SCHED_CASS`

**Config:**
```kconfig
CONFIG_SCHED_CASS=y
```

**Beneficio:** Planificador que entiende la asimetría big.LITTLE. Coloca tareas en el núcleo más apropiado según su carga y capacidad. Mejora rendimiento y eficiencia energética.

---

### 6. PELT Compatibility Layer (MEDIO IMPACTO)

**Archivos a portar:**
- Parches en `kernel/sched/` para permitir coexistencia WALT+PELT
- Config: `CONFIG_PELT_COMPATIBILITY_LAYER=y`

**Beneficio:** Permite tener lo mejor de ambos mundos: WALT para precisión en cargas móviles y PELT como respaldo para compatibilidad.

---

### 7. RT Softirq Aware Scheduling (MEDIO IMPACTO)

**Archivos a portar:**
- Parches en scheduler para priorizar softirqs en tiempo real
- Config: `CONFIG_RT_SOFTIRQ_AWARE_SCHED=y`

**Beneficio:** Mejora la respuesta de tareas RT (audio, input) cuando hay interrupciones de software pendientes.

---

### 8. UCLAMP buckets=20 + UCLAMP_ASSIST (BAJO-MEDIO)

**LOLZ tiene:**
```kconfig
CONFIG_UCLAMP_BUCKETS_COUNT=20
CONFIG_UCLAMP_ASSIST=y
```
AOSPA no tiene estas líneas. Requiere verificar si el código soporta más buckets.

**Beneficio:** Mayor granularidad en limits de utilización por tarea, mejor aislamiento de carga.

---

## Resumen de Portabilidad

| Prioridad | Feature | Impacto | Esfuerzo | Archivos |
|-----------|---------|---------|----------|----------|
| 🔴 1 | Simple LMK | Alto | Fácil | 3-5 archivos |
| 🟠 2 | Devfreq Boost | Alto | Fácil | 4-5 archivos |
| 🟡 3 | BBR default | Medio | 1 línea | 1 archivo (config) |
| 🟡 4 | CFQ Group IO | Medio | 1 línea | 1 archivo (config) |
| 🟢 5 | CASS Scheduler | Alto | Moderado | 3-4 archivos |
| 🟢 6 | PELT compat layer | Medio | Moderado | Parches scheduler |
| 🟢 7 | RT softirq sched | Medio | Moderado | Parches scheduler |
| ⚪ 8 | UCLAMP buckets | Bajo | Bajo | Config + verificar código |

---

## Clasificación por Impacto/Riesgo (Tiers)

### 🟢 TIER 1 — Definitivamente vale la pena ✅

| Feature | Impacto | Riesgo | Estado |
|---------|---------|--------|--------|
| **Schedutil rate limits** (UP=500, DOWN=1000) | 🔥 Alto | 🟢 Muy bajo | ✅ Aplicado |
| **Dead Code Elimination** | 🟡 Medio | 🟢 Muy bajo | ✅ Aplicado |
| **CFQ Group IO** | 🔥 Alto | 🟢 Muy bajo | ✅ Aplicado |
| **Simple LMK** | 🔥 Alto | 🟡 Medio | ✅ Aplicado |
| **Devfreq Boost** | 🔥 Alto | 🟢 Bajo | ✅ Aplicado |
| **BBR default TCP** | 🟡 Medio | 🟢 Muy bajo | ✅ Aplicado |

### 🟡 TIER 2 — Vale la pena, pendiente

| Feature | Impacto | Riesgo | Esfuerzo | Archivos |
|---------|---------|--------|----------|----------|
| **IRQ Sbalance** | 🟡 Medio | 🟢 Bajo | 3 archivos | `kernel/irq/sbalance.c` + Kconfig/Makefile |
| **PSTORE (RAM+console+pmsg)** | 🔥 Debug | 🟢 Muy bajo | Config | `CONFIG_PSTORE_RAM`, `_CONSOLE`, `_PMSG` |
| **EROFS kthread + HIPRI** | 🟡 Medio | 🟢 Bajo | Config | `CONFIG_EROFS_FS_PCPU_KTHREAD`, `_HIPRI` |
| **Extra crypto** (ChaCha20, CMAC, CTR, XCBC) | 🟢 Bajo | 🟢 Muy bajo | Config | `CONFIG_CRYPTO_*` |
| **LIRC / RC Core** | 🟢 Bajo | 🟢 Muy bajo | Config | `CONFIG_LIRC`, `CONFIG_RC_CORE` |
| **Backlight KTD3136 + TI LMU** | 🟡 Medio | 🟢 Bajo | Config | `CONFIG_BACKLIGHT_KTD3136_MI439` |
| **Fingerprint (FPC + Goodix)** | 🟢 Bajo | 🟢 Muy bajo | Config | `CONFIG_FPR_FPC_MI439`, `GOODIX` |
| **UCLAMP buckets=20** | 🟢 Bajo | 🟢 Bajo | Config | `CONFIG_UCLAMP_BUCKETS_COUNT=20` |
| **RT Softirq Aware Scheduling** | 🟡 Medio | 🟢 Bajo | Bajo | Parche scheduler pequeño |

### 🔵 TIER 3 — Poco impacto, opcionales

| Feature | Impacto | Riesgo | Esfuerzo |
|---------|---------|--------|----------|
| `CONFIG_TRACE_GPU_MEM` | 🟢 Debug GPU | 🟢 Muy bajo | Config |
| `CONFIG_GKI_HIDDEN_GPU_CONFIGS` | 🟢 Bajo | 🟢 Muy bajo | Config |
| Compresión initramfs LZMA/XZ | 🟢 Bajo | 🟢 Muy bajo | Config |
| `CONFIG_SONY_FF` (control PS) | 🟢 Bajo | 🟢 Muy bajo | Config |
| `CONFIG_COMPAT_VDSO` | 🟢 Bajo | 🟢 Muy bajo | Config |

### 🔴 TIER 4 — NO recomendado

| Feature | Riesgo | Razón |
|---------|--------|-------|
| ⚠️ **Fast Charge Forzado** (`fastchg.h`) | 🔴 ALTO | Fuerza corriente sin negociación, puede dañar USB |
| ⚠️ **CASS Scheduler** | 🔴 ALTO | Inestable en 4.19, bootloop potencial, WALT ya cumple |
| ⚠️ **CPU Input Boost (LOLZ custom)** | 🔴 Innecesario | AOSPA ya tiene `CONFIG_CPU_BOOST=y`, conflicto |
| ⚠️ **PELT Compatibility Layer** | 🔴 Medio-Alto | Complejidad innecesaria, balanceo silencioso dañado |

---

## Dónde encontrar los archivos en LOLZ

```
Kernel origen: /home/Tiopaz/NewSystem/Movil/Kernels/lolz-redmi8
Rama origen: v29

Archivos clave:
  lolz-redmi8/drivers/android/simple_lmk.c
  lolz-redmi8/drivers/android/psi.c
  lolz-redmi8/drivers/devfreq/devfreq_boost.c
  lolz-redmi8/include/linux/devfreq_boost.h
  lolz-redmi8/include/linux/psi.h
  lolz-redmi8/kernel/sched/psi.c
  lolz-redmi8/kernel/sched/cass.c
  lolz-redmi8/kernel/sched/cass_rt.h
  lolz-redmi8/arch/arm64/configs/vendor/xiaomi-sdm439.config (configs de referencia)
```

---

## Notas

- AOSPA ya tiene WALT, WireGuard, EROFS, exFAT, NTFS, IR blaster — **no tocar**
- La rama `vauxite-Ksu-Next-Lolz-v29` parte de `vauxite-Ksu-Next` (sin NetHunter) para mantenerlo limpio
- Hacer commits atómicos: un commit por feature, con mensaje descriptivo
- Verificar que cada feature compile antes de pasar a la siguiente
- Usar `diff` contra LOLZ para asegurar que el port sea exacto
