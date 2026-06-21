#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# Build script for AOSPA Vauxite kernel (Redmi 8A / olivelite)
# ============================================================
# Toolchain: ANDROID21 Clang 19.0.1 (same as Jprimero uses)
# Config: extracted from working kernel
# ============================================================

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT_DIR="$SCRIPT_DIR/out"

# --- Toolchain ---
ANDROID21="/home/Tiopaz/NewSystem/01_Proyectos/Movil/Compiladores/ANDROID21"
export PATH="$ANDROID21/bin:$PATH"
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-

# --- Clean ---
rm -rf "$OUT_DIR"
mkdir "$OUT_DIR"

# --- Config ---
# Use the exact config from the working kernel
cp "$SCRIPT_DIR/vauxite.config" "$OUT_DIR/.config"

# Disable KGDB (incompatible with Clang 19's constraint checking)
scripts/config --file "$OUT_DIR/.config" \
    -d CONFIG_KGDB \
    -d CONFIG_KGDB_SERIAL_CONSOLE \
    -d CONFIG_KGDB_TESTS \
    -d CONFIG_KGDB_KDB

make O="$OUT_DIR" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig

# Copiar generated headers (workaround Clang 19 + O=out)
mkdir -p "$OUT_DIR/arch/arm64/include"
cp -r arch/arm64/include/generated "$OUT_DIR/arch/arm64/include/"

# --- KernelSU-Next (manual hooks) ---
scripts/config --file "$OUT_DIR/.config" \
    --enable CONFIG_KSU \
    --enable CONFIG_KSU_MANUAL_HOOK

# --- Build ---
make O="$OUT_DIR" -j"$(nproc)" \
    ARCH=arm64 \
    CROSS_COMPILE=aarch64-linux-gnu- \
    CC=clang \
    CLANG_TRIPLE=aarch64-linux-gnu- \
    LLVM_IAS=1 \
    KCFLAGS="-Wno-error"

echo ""
echo "=== Build complete ==="
ls -lh "$OUT_DIR/arch/arm64/boot/Image.gz-dtb" "$OUT_DIR/arch/arm64/boot/dtbo.img"
