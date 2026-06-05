Kernel AOSPA Vauxite — Redmi 8A (olivelite)
============================================

Linux 4.19.325 arm64 para AOSPA, basado en android-4.19-stable.

**Distribución:** Arch Linux. Mi máquina tiene 23 GB de RAM, y aún así
la compilación se pone justa. El paso final (`ldd`) consume mucha memoria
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

Este kernel es el que uso en mi Redmi 8A para AOSPA / Bliss ROM, con
soporte para KernelSU-Next y NetHunter. El objetivo era tener un kernel
funcional que compile con Clang 19 sin errores, y que además tenga root
con KernelSU-Next y soporte para NetHunter.

---------------------------------------------------------------------------
Índice
---------------------------------------------------------------------------

1.  Build y problemas al compilar
2.  Compatibilidad con Clang 19
3.  Touchscreen ILITEK — pantalla que no dormía
4.  KernelSU-Next (v3.2.0-legacy)
5.  Arreglo de ksu_handle_sys_reboot
6.  NetHunter
7.  Ramas del repositorio

---------------------------------------------------------------------------
1. Build y problemas al compilar
---------------------------------------------------------------------------

El kernel original de AOSPA no compila directamente con Clang 19. Me
encontré con varios errores de compilación que tuve que ir resolviendo
uno por uno.

```bash
# Un solo comando, todo automático:
./build-aospa.sh

# O paso a paso (ver BUILD.md):
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
export PATH=/home/Tiopaz/NewSystem/Movil/Compiladores/ANDROID21/bin:$PATH

rm -rf out && mkdir out
cp vauxite.config out/.config

# Obligatorio: desactivar KGDB
scripts/config --file out/.config \
    -d CONFIG_KGDB \
    -d CONFIG_KGDB_SERIAL_CONSOLE \
    -d CONFIG_KGDB_TESTS \
    -d CONFIG_KGDB_KDB

make O=out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig

make O=out -j$(nproc) \
    ARCH=arm64 \
    CROSS_COMPILE=aarch64-linux-gnu- \
    CC=clang \
    CLANG_TRIPLE=aarch64-linux-gnu- \
    LLVM_IAS=1 \
    KCFLAGS="-Wno-error"

# Los archivos para flashear:
# out/arch/arm64/boot/Image.gz-dtb
# out/arch/arm64/boot/dtbo.img
```

Los flags clave:
- `CC=clang CLANG_TRIPLE=aarch64-linux-gnu-` — usa Clang como compilador
- `LLVM_IAS=1` — usa el ensamblador de LLVM (no el de GNU)
- `KCFLAGS="-Wno-error"` — sin esto, Clang 19 tira errores por warnings
  que antes no existían y la compilación se detiene

Requiere Clang 19.0.1 en la ruta `/home/Tiopaz/NewSystem/Movil/Compiladores/ANDROID21`
y tener instalado `aarch64-linux-gnu-` (GNU binutils para el linkeado).

---------------------------------------------------------------------------
2. Compatibilidad con Clang 19
---------------------------------------------------------------------------

Este fue el primer problema. El kernel 4.19 fue escrito para GCC, y Clang 19
es mucho más estricto con ciertas cosas. Estos son los parches que tuve que
aplicar para que el kernel compile:

| Archivo | Qué hice | Por qué fallaba |
|---------|----------|-----------------|
| `arch/arm64/include/asm/kgdb.h` | Vacié la función `arch_kgdb_breakpoint()` | Clang 19 no acepta `"brk %0" : "I"(0x401)`. El constraint `"I"` para el valor inmediato 0x401 lo rechaza. |
| `arch/arm64/include/asm/stack_pointer.h` | Cambié `register ... asm("sp")` por una macro que hace `mov %0, sp` | Clang 19 no permite declarar variables de registro con `asm("sp")` porque entra en conflicto con la ABI de AArch64. |
| `arch/arm64/include/asm/vdso/gettimeofday.h` | Reemplacé `register ... asm("x0")`/`asm("x1")`/`asm("x8")` por argumentos de asm normales | Clang 19 rechaza el uso de registros dedicados como variables de registro. |
| `fs/read_write.c` | Añadí un cast a `void *` en el callback de NFS | Clang 19 no permite asignar un puntero de función de un tipo a otro incompatible directamente. |

Además, tuve que desactivar KGDB en la configuración. El inline asm de KGDB
usa `"brk %0" : "I"(0x401)` y Clang 19 lo rechaza. No importa, KGDB no se usa.

Y el flag `KCFLAGS="-Wno-error"` fue necesario porque Clang 19 encuentra
warnings que GCC no veía. Sin ese flag, la compilación se detiene.

Ninguno de estos cambios modifica el comportamiento del kernel. Solo hacen
que compile con Clang 19. Si usas GCC o Clang 14-17, no los necesitas.

---------------------------------------------------------------------------
3. Touchscreen ILITEK — la pantalla no dormía
---------------------------------------------------------------------------

Este fue el problema más tedioso. Cuando apagaba la pantalla, el teléfono
se despertaba solo después de unos ~4.5 segundos. En los logs aparecía:

```
WAKE_REASON_GESTURE
com.android.systemui:UNLOCK_DREAMING
```

**Primer intento (malo):** Pensé que el problema era que el driver recargaba
el firmware del touch cada vez que se activaba la pantalla. Hice un parche
para saltar esa recarga (commit `5ec209bf`, descartado). Eso causaba que el
touch no respondiera los primeros ~300ms después de encender la pantalla.
Un desastre. Lo revertí.

**Solución real — Fix 1 (irq_wake):** El driver tenía `enable_irq_wake()`
y `disable_irq_wake()` en el bloque de gestos (`if (idev->gesture)`).
Incluso con los gestos desactivados, esas llamadas mantenían la IRQ del
touch como fuente de wakeup. Las comenté. Ahora el touch no puede
despertar el teléfono.

**Solución real — Fix 2 (orden de IRQ):** Cuando la pantalla se activaba,
el proceso era:
1. mdss (pantalla) llama a `xiaomi_sdm439_ilitek_call_resume_work()`
2. Esa función encendía la IRQ del touch (`ilitek_plat_irq_enable()`)
3. Luego programaba una workqueue para recargar el firmware
4. Pero la IRQ ya estaba activa, y el IC del touch estaba en un estado
   intermedio → eventos espurios

La solución fue mover `ilitek_plat_irq_enable()` desde la función de mdss
hacia adentro de `ilitek_resume_work_handler()`, que se ejecuta después
de que el firmware se recarga completamente. Así la IRQ solo se activa
cuando el touch está listo.

**Nota:** Aunque el fix evita que el touch desencadene wakes, el verdadero
culpable del despertar a los ~4.5 segundos es SystemUI (el Doze/Dream
service de Android). Si el problema persiste, desactivar "Ambient display"
y "Levantar para activar" en Ajustes > Pantalla.

---------------------------------------------------------------------------
4. KernelSU-Next v3.2.0-legacy
---------------------------------------------------------------------------

KernelSU-Next da acceso root sin modificar las particiones del sistema.
Se puede ocultar de apps bancarias usando versiones "spoofed" del APK.

Elegí la rama `legacy` porque los kernels 4.19 tienen kprobes inestables.
Los hooks manuales son más confiables y evitan bootloops.

Lo que hice para integrarlo:
1. Cloné KernelSU-Next (rama `legacy`) en la raíz del kernel
2. Creé un symlink: `drivers/kernelsu/` → `KernelSU-Next/kernel/`
3. Añadí `obj-$(CONFIG_KSU) += kernelsu/` al final de `drivers/Makefile`
4. Añadí `source "drivers/kernelsu/Kconfig"` al final de `drivers/Kconfig`
5. Inserté hooks manuales en 5 syscalls del kernel:
   - `fs/exec.c` — `ksu_handle_execveat`
   - `fs/open.c` — `ksu_handle_faccessat`
   - `fs/read_write.c` — `ksu_handle_sys_read`
   - `fs/stat.c` — `ksu_handle_stat`
   - `kernel/reboot.c` — `ksu_handle_sys_reboot`
6. En la configuración: `CONFIG_KSU=y` y `CONFIG_KSU_MANUAL_HOOK=y`

Además, el Kbuild de KernelSU-Next aplica parches automáticos a:
`fs/namespace.c`, `fs/internal.h`, `include/linux/seccomp.h`,
`security/selinux/*` — todo en tiempo de compilación.

---------------------------------------------------------------------------
5. Arreglo de ksu_handle_sys_reboot
---------------------------------------------------------------------------

Este error me tuvo horas. KernelSU-Next no funcionaba. `ksud` (el daemon
de KernelSU) siempre devolvía error.

**Cómo funciona la supercall de KernelSU:**
- `ksud` llama al syscall `reboot()` con valores especiales:
  `magic1 = 0xDEADBEEF`, `magic2 = 0xCAFEBABE`
- El hook en `kernel/reboot.c` detecta esos valores y, en vez de reiniciar,
  escribe el file descriptor del driver de KSU en el cuarto argumento
- `ksud` recibe el fd y lo usa para comunicarse con el kernel

**El error:** KernelSU-Next incluye el hook con esta firma:
```c
extern int ksu_handle_sys_reboot(int *magic1, int *magic2,
                                  unsigned int *cmd, void __user **arg);
```
Pero la función real en `KernelSU-Next/kernel/supercall.c` espera los
valores directamente, no punteros:
```c
int ksu_handle_sys_reboot(int magic1, int magic2,
                           unsigned int cmd, void __user *arg);
```

¿Qué pasaba? En lugar de pasar los valores mágicos `0xDEADBEEF` y
`0xCAFEBABE`, se estaban pasando las direcciones de stack donde estaban
guardados. La función recibía basura (los 32 bits bajos de una dirección
de stack), nunca reconocía los valores mágicos, y `ksud` obtenía `EBADF`.

**Solución:** Cambiar la declaración y la llamada para pasar los argumentos
por valor, no por puntero. KernelSU-Next funciona perfectamente después.

---------------------------------------------------------------------------
6. NetHunter
---------------------------------------------------------------------------

NetHunter (Kali NetHunter) convierte el teléfono en una plataforma de
pentesting. Necesita drivers específicos en el kernel para funcionar:
monitor mode en WiFi, HID attacks, USB gadget attacks, RNDIS, etc.

**Todos los cambios que hice fueron en la configuración del kernel
(`vauxite.config`), no en el código fuente** (con una excepción:
el fix de NFS para Clang 19). Solo edité el `.config` y corrí
`olddefconfig` para resolver dependencias.

Todos los drivers los puse como `=y` (built-in), no como `=m` (módulo).
Explico por qué abajo.

---------------------------------------------------------------------------
6a. Drivers para NetHunter
---------------------------------------------------------------------------

**WiFi USB externo:**
Dispositivos conectados por USB
```
CONFIG_MT7601U=y
CONFIG_USB_RTL8150=y
CONFIG_USB_LAN78XX=y
```

**MAC80211 (pila WiFi moderna):**
Sin esto, los adaptadores externos no entienden 802.11
```
CONFIG_MAC80211=y
CONFIG_MAC80211_LEDS=y
CONFIG_MAC80211_MESH=y
```

**Bluetooth:**
Para teclados, ratones y ataques HID Bluetooth
```
CONFIG_BT_HCIBTUSB=y
CONFIG_BT_HCIBTUSB_BCM=y
CONFIG_BT_HCIBTUSB_RTL=y
CONFIG_BT_HCIUART=y
CONFIG_BT_HCIUART_H4=y
CONFIG_BT_HCIBCM203X=y
CONFIG_BT_HCIBPA10X=y
CONFIG_BT_HCIBFUSB=y
CONFIG_BT_HCIVHCI=y
CONFIG_BT_BREDR=y
CONFIG_BT_RFCOMM=y
CONFIG_BT_RFCOMM_TTY=y
CONFIG_BT_BNEP=y
CONFIG_BT_BNEP_MC_FILTER=y
CONFIG_BT_BNEP_PROTO_FILTER=y
CONFIG_BT_HIDP=y
CONFIG_BT_HS=y
CONFIG_BT_LE=y
CONFIG_BT_LEDS=y
```

**USB Gadget:**
Hace que el teléfono emule dispositivos (Ethernet, serial, HID)
```
CONFIG_USB_CONFIGFS_ACM=y
CONFIG_USB_CONFIGFS_OBEX=y
CONFIG_USB_CONFIGFS_ECM=y
CONFIG_USB_CONFIGFS_ECM_SUBSET=y
CONFIG_USB_CONFIGFS_EEM=y
```

**HIDRAW:**
Para ataques HID (teclado USB BadUSB)
```
CONFIG_HIDRAW=y
CONFIG_HID_BATTERY_STRENGTH=y
```

**Serial USB:**
Para conectarse a routers, switches, micros por UART
```
CONFIG_USB_SERIAL_GENERIC=y
CONFIG_USB_SERIAL_CH341=y
CONFIG_USB_SERIAL_CP210X=y
CONFIG_USB_SERIAL_FTDI_SIO=y
CONFIG_USB_SERIAL_PL2303=y
```

**RNDIS:**
Compartir internet o acceder como USB tether
```
CONFIG_USB_NET_RNDIS_HOST=y
CONFIG_USB_NET_RNDIS_WLAN=y
CONFIG_USB_IPHETH=y
```

**NFS:**
Para montar por red sin depender de Android
```
CONFIG_NFS_FS=y
CONFIG_NFS_V2=y
CONFIG_NFS_V3=y
CONFIG_NFS_V4=y
CONFIG_LOCKD=y
CONFIG_SUNRPC=y
```
Además de la configuración, hice un fix para que compile con Clang 19:
`fs/read_write.c` necesitaba un cast a `void *` en el callback
`readpage_async_filler` (el compilador no aceptaba tipos de puntero
a función incompatibles).

**Networking extra:**
```
CONFIG_VSOCKETS=y        # Comunicación host-huésped VM
CONFIG_NETLINK_DIAG=y     # Diagnóstico de sockets para monitor mode
```

**SYSVIPC:**
Necesario para que algunos procesos de NetHunter (y herramientas
Unix en general) usen colas de mensajes y memoria compartida
```
CONFIG_SYSVIPC=y
```

---------------------------------------------------------------------------
6b. ¿Por qué usé =y (built-in) y no =m (módulo)?
---------------------------------------------------------------------------

El kernel de Android sí soporta módulos (CONFIG_MODULES=y), pero
usarlos directamente no es práctico en un teléfono por varias
razones:

**1. Firma obligatoria de módulos (CONFIG_MODULE_SIG_FORCE=y)**

El kernel tiene activada la verificación de firmas en módulos.
Revisalo vos mismo en `vauxite.config`:
```
CONFIG_MODULE_SIG=y
CONFIG_MODULE_SIG_FORCE=y
CONFIG_MODULE_SIG_ALL=y
```
Esto significa que CUALQUIER archivo `.ko` que quieras cargar debe
estar firmado con la clave privada del kernel en el momento de la
compilación. Si compilás un driver como `=m`, después tenés que
firmarlo a mano con `scripts/sign-file`, y funciona solo para esa
compilación específica. En la práctica: una complicación al pedo.

**2. Android no carga módulos al arrancar**

En un Linux de escritorio, los módulos están en `/lib/modules/` y
se cargan automáticamente con `modprobe` cuando se necesita un driver.
Android no tiene esto. No hay un init standard que explore y cargue
módulos del kernel al boot. Tendrías que:
- Copiar los `.ko` a una partición como `/vendor/lib/modules/`
- Cargarlos manualmente con `insmod` después de cada boot, o
- Escribir un servicio init personalizado

Si el adaptador WiFi que querés usar necesita el driver antes de que
termine el boot, no sirve. Con `=y`, el driver ya está disponible
desde que arranca el kernel.

**3. Plug-and-play con dispositivos USB**

NetHunter es todo sobre conectar cosas por USB: adaptadores WiFi
(MT7601U), serial UART (CP210X, FTDI, CH341), teclados HID. Cuando
conectás un adaptador WiFi a un teléfono, el kernel lo detecta y
busca el driver al instante.
- Con `=y`: el driver está en la imagen del kernel → el dispositivo
  funciona al conectarlo sin hacer nada más
- Con `=m`: el kernel encuentra el dispositivo pero no tiene el
  driver → necesitás cargar el módulo a mano cada vez que conectás
  algo nuevo

Para un escenario de pentesting donde querés cambiar de adaptadores
rápido, no podés andar cargando módulos a mano cada vez.

**4. El tamaño no es problema**

Los drivers que agregué ocupan unos pocos kilobytes en la imagen del
kernel. El `Image.gz-dtb` final pesa ~18 MB. No hay razón para
ahorrar espacio en un SDM439 con 3-4 GB de RAM.

**En resumen:** `=y` es más simple, más confiable, y no tiene
desventajas reales en este hardware. Los módulos (`=m`) serían una
optimización innecesaria que solo agrega pasos extra sin beneficio.

---------------------------------------------------------------------------
7. Ramas del repositorio
---------------------------------------------------------------------------

Organicé todo en tres ramas, cada una encima de la anterior:

| Rama | Contenido |
|------|-----------|
| `vauxite` | Base: Clang 19 compat + build script + ILITEK fixes |
| `vauxite-Ksu-Next` | Todo lo de vauxite + KernelSU-Next |
| `vauxite-Ksu-Next-Nethunter` | Todo lo anterior + NetHunter |

La rama `vauxite-Ksu-Next-Nethunter` es la más completa. Las otras dos
existen para tener versiones más limpias sin funcionalidades que no todos
necesitan.

---------------------------------------------------------------------------

Para compilar: ver `BUILD.md` (guía detallada paso a paso).
