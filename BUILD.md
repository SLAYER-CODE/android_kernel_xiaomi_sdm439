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

## KernelSU-Next integration (v3.2.0-legacy, manual hooks)

### Overview

- **Project:** [KernelSU-Next](https://github.com/KernelSU-Next/KernelSU-Next) (rama `legacy`)
- **Hook mode:** Manual hooks (estáticos, no kprobes — más estables en kernel 4.19)
- **KSU Manager:** [`KernelSU_Next_v3.2.0_33129-release.apk`](https://github.com/KernelSU-Next/KernelSU-Next/releases)

### Step 1: Clone KernelSU-Next

```bash
cd /path/to/kernel-source

# Ramas disponibles: main (GKI 6.x), next (no-GKI 5.10+), legacy (4.14/4.19)
git clone --depth=1 --branch=legacy \
    https://github.com/KernelSU-Next/KernelSU-Next.git
```

### Step 2: Symlink + Makefile + Kconfig

```bash
# Symlink (el build system compila drivers/kernelsu/)
ln -sf ../KernelSU-Next/kernel drivers/kernelsu

# Añadir al final de drivers/Makefile
echo "obj-\$(CONFIG_KSU) += kernelsu/" >> drivers/Makefile

# Añadir antes del endmenu en drivers/Kconfig
echo 'source "drivers/kernelsu/Kconfig"' >> drivers/Kconfig
```

### Step 3: Activar en la configuración

```bash
scripts/config --file out/.config \
    --enable CONFIG_KSU \
    --enable CONFIG_KSU_MANUAL_HOOK
```

Nota: `CONFIG_KSU_MANUAL_HOOK` se auto-habilita cuando `CONFIG_KPROBES` no está activo. No usar `CONFIG_KSU_KPROBES_HOOK` en kernels < 5.10.

### Step 4: Añadir hooks manuales (5 archivos)

Los hooks son llamadas a funciones de KernelSU-Next dentro del kernel source. Se protegen con `#ifdef CONFIG_KSU` para no afectar builds sin KSU.

#### 4a. `fs/exec.c` — hook de execve

```c
#ifdef CONFIG_KSU
extern int ksu_handle_execveat(int *fd, struct filename **filename_ptr,
                               void *argv, void *envp, int *flags);
#endif

int do_execve(struct filename *filename,
    const char __user *const __user *__argv,
    const char __user *const __user *__envp)
{
    struct user_arg_ptr argv = { .ptr.native = __argv };
    struct user_arg_ptr envp = { .ptr.native = __envp };
#ifdef CONFIG_KSU
    ksu_handle_execveat((int *)AT_FDCWD, &filename, &argv, &envp, 0);
#endif
    return do_execveat_common(AT_FDCWD, filename, argv, envp, 0);
}
```

#### 4b. `fs/open.c` — hook de faccessat

```c
#ifdef CONFIG_KSU
extern int ksu_handle_faccessat(int *dfd, const char __user **filename_user,
                                int *mode, int *flags);
#endif

SYSCALL_DEFINE3(faccessat, int, dfd, const char __user *, filename, int, mode)
{
#ifdef CONFIG_KSU
    ksu_handle_faccessat(&dfd, &filename, &mode, NULL);
#endif
    return do_faccessat(dfd, filename, mode);
}
```

#### 4c. `fs/read_write.c` — hook de read

```c
#ifdef CONFIG_KSU
extern void ksu_handle_sys_read(unsigned int fd);
#endif

SYSCALL_DEFINE3(read, unsigned int, fd, char __user *, buf, size_t, count)
{
#ifdef CONFIG_KSU
    ksu_handle_sys_read(fd);
#endif
    return ksys_read(fd, buf, count);
}
```

#### 4d. `fs/stat.c` — hook de newfstatat

```c
#ifdef CONFIG_KSU
extern int ksu_handle_stat(int *dfd, const char __user **filename_user,
                           int *flags);
#endif

SYSCALL_DEFINE4(newfstatat, int, dfd, const char __user *, filename,
        struct stat __user *, statbuf, int, flag)
{
    struct kstat stat;
    int error;

#ifdef CONFIG_KSU
    ksu_handle_stat(&dfd, &filename, &flag);
#endif
    error = vfs_fstatat(dfd, filename, &stat, flag);
    if (error)
        return error;
    return cp_new_stat(&stat, statbuf);
}
```

#### 4e. `kernel/reboot.c` — hook de instalación (supercall)

```c
#ifdef CONFIG_KSU
extern int ksu_handle_sys_reboot(int *magic1, int *magic2, unsigned int *cmd,
                              void __user **arg);
#endif

SYSCALL_DEFINE4(reboot, int, magic1, int, magic2, unsigned int, cmd,
        void __user *, arg)
{
    struct pid_namespace *pid_ns = task_active_pid_ns(current);
    char buffer[256];
    int ret = 0;

#ifdef CONFIG_KSU
    ksu_handle_sys_reboot(&magic1, &magic2, &cmd, &arg);
#endif
    /* ... resto del syscall ... */
}
```

### Step 5: Parches automáticos del Kbuild

Al compilar con `CONFIG_KSU=y`, el sistema de build de KernelSU-Next (`KernelSU-Next/kernel/Kbuild`) aplica parches automáticos adicionales:

| Archivo | Cambio |
|---------|--------|
| `fs/internal.h` | Declara `path_umount()` |
| `fs/namespace.c` | Añade `can_umount()` + `path_umount()` (para desmontar puntos de montaje de root) |
| `include/linux/seccomp.h` | Añade `atomic_t filter_count` a `struct seccomp` (tracking de filtros seccomp) |
| `security/selinux/*` | Introduce helpers `selinux_inode()` + `selinux_cred()` y reemplaza accesos directos a `i_security`/`cred->security` |

No requieren intervención manual — se aplican automáticamente en tiempo de compilación.

### Step 6: Compilar y empaquetar

```bash
# Compilar normalmente
./build-aospa.sh

# Empaquetar con template AnyKernel3 / LOLZ
mkdir -p /tmp/package
cp out/arch/arm64/boot/Image.gz-dtb /tmp/package/
cp out/arch/arm64/boot/dtbo.img /tmp/package/
# Copiar META-INF/, tools/, anykernel.sh de un template existente
cd /tmp/package && zip -r9 kernel-ksu-next.zip .
```

### Step 7: Instalar en el dispositivo

1. Flashear el zip desde OrangeFox / TWRP
2. Instalar apk: `KernelSU_Next_v3.2.0_33129-release.apk`
3. Opcional: usar la versión **spoofed** si apps bancarias detectan KernelSU

### Verificación

```bash
# Con el teléfono funcionando:
adb shell su -c dmesg | grep KernelSU
# Debería mostrar:
#   KernelSU: newfstatat su->sh!
#   KernelSU: faccessat su->sh!
#   KernelSU: do_execveat_common su found
```

### Cambios de funciones según la rama de KernelSU-Next

| Rama | Target | Hook recomendado |
|------|--------|------------------|
| `main` | GKI 6.x+ | kprobe (automático) |
| `next` | no-GKI 5.10+ | kprobe (automático) |
| **`legacy`** | **4.14 / 4.19** | **manual hooks (esta guía)** |

Razón: los kernels 4.19 pueden tener kprobes inestables o directamente no soportar `HAVE_SYSCALL_TRACEPOINTS`. Los hooks manuales evitan bootloops y son igual de funcionales.
