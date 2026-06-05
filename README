Cómo compilar el kernel SDM439 4.19 para Redmi 8A (olivelite)
==============================================================

Este documento cuenta mi experiencia compilando el kernel 4.19 del
Redmi 8A para que funcione con Clang 19 (ANDROID21). Si tienes un
SDM439 o un clon (olivelite, olivewood, cereus), esto te va a servir.

Linux 4.19.325, basado en android-4.19-stable de AOSPA.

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
