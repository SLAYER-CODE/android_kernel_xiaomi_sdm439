# Build AOSPA Vauxite kernel for Redmi 8A (olivelite)

## Requirements

- **Toolchain:** ANDROID21 Clang 19.0.1
  - Path: `/home/Tiopaz/NewSystem/Movil/Compiladores/ANDROID21`
- **Cross-compiler:** `aarch64-linux-gnu-` (GNU binutils for linking)
- **Host:** Linux x86_64

## Quick build

```bash
./build-aospa.sh
```

## Step by step

### 1. Clean & setup config

```bash
export ANDROID21=/home/Tiopaz/NewSystem/Movil/Compiladores/ANDROID21
export PATH=$ANDROID21/bin:$PATH
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-

rm -rf out && mkdir out
cp vauxite.config out/.config

# Disable KGDB (incompatible with Clang 19)
scripts/config --file out/.config \
    -d CONFIG_KGDB \
    -d CONFIG_KGDB_SERIAL_CONSOLE \
    -d CONFIG_KGDB_TESTS \
    -d CONFIG_KGDB_KDB

make O=out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
```

### 2. Build

```bash
make O=out -j$(nproc) \
    ARCH=arm64 \
    CROSS_COMPILE=aarch64-linux-gnu- \
    CC=clang \
    CLANG_TRIPLE=aarch64-linux-gnu- \
    LLVM_IAS=1 \
    KCFLAGS="-Wno-error"
```

### 3. Package (flasheable zip)

Use an existing AnyKernel3 or LOLZ template:

```bash
mkdir -p /tmp/package
cp out/arch/arm64/boot/Image.gz-dtb /tmp/package/
cp out/arch/arm64/boot/dtbo.img /tmp/package/
# Copy template files (META-INF, tools/, anykernel.sh)
zip -r9 kernel.zip .
```

### 4. Flash

- Reboot to OrangeFox recovery
- Flash `kernel.zip` from `/sdcard1/`
- Reboot

## Edits applied to source

These changes were needed for Clang 19 compatibility:

| File | Change |
|------|--------|
| `arch/arm64/include/asm/kgdb.h` | Empty `arch_kgdb_breakpoint()` (Clang rejects `"brk %0" : "I"` for `0x401`) |
| `arch/arm64/include/asm/stack_pointer.h` | Replace `register ... asm("sp")` with macro + `mov %0, sp` |
| `arch/arm64/include/asm/vdso/gettimeofday.h` | Replace `register ... asm("x0/x1/x8")` with plain asm args + explicit x8 mov |

No kernel logic was changed.
