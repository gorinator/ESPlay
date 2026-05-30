#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

echo
echo " [ESPlay] Build esplay_merged.bin"
echo " ====================================="
echo

# ===================================================================
#  CONFIG  -  keep in sync with firmware/esplay/partitions.csv
#    spiffs partition: offset=0x290000, size=0x170000 (1507328 bytes)
#  Uses SPIFFS (not LittleFS) - avoids name_max incompatibility in
#  joltwallet esp_littlefs (CONFIG_LITTLEFS_OBJ_NAME_LEN=64 vs
#  mklittlefs LFS_NAME_MAX=255 causes mount failure on core 3.x)
# ===================================================================
SPIFFS_ADDR=0x290000
SPIFFS_SIZE=1507328
SPIFFS_BLOCK=4096
SPIFFS_PAGE=256

FQBN="esp32:esp32:esp32c3:CDCOnBoot=cdc,FlashSize=4M"

SKETCH_DIR="firmware/esplay"
DATA_DIR="data"
BUILD_TEMP=".build_temp"
DIST_DIR="dist"

# ===================================================================
#  TOOL CHECK
# ===================================================================
echo "[Checking tools]"
MISSING=0

if ! command -v arduino-cli &>/dev/null; then
    echo "  [MISSING] arduino-cli"
    echo "            Install: https://arduino.github.io/arduino-cli/installation/"
    echo "            Then:    arduino-cli core install esp32:esp32"
    MISSING=1
else
    echo "  [OK] arduino-cli"
fi

# mkspiffs is bundled with the Arduino ESP32 core
MKSPIFFS=""
MKSPIFFS_CANDIDATES=(
    "$HOME/.arduino15/packages/esp32/tools/mkspiffs/0.2.3/mkspiffs"
    "$HOME/Library/Arduino15/packages/esp32/tools/mkspiffs/0.2.3/mkspiffs"
    "/root/.arduino15/packages/esp32/tools/mkspiffs/0.2.3/mkspiffs"
)
if command -v mkspiffs &>/dev/null; then
    MKSPIFFS="mkspiffs"
else
    for c in "${MKSPIFFS_CANDIDATES[@]}"; do
        if [[ -x "$c" ]]; then MKSPIFFS="$c"; break; fi
    done
fi
if [[ -z "$MKSPIFFS" ]]; then
    echo "  [MISSING] mkspiffs"
    echo "            Run: arduino-cli core install esp32:esp32"
    echo "            mkspiffs is bundled with the ESP32 core."
    MISSING=1
else
    echo "  [OK] mkspiffs  via $MKSPIFFS"
fi

ESPTOOL=""
if command -v esptool &>/dev/null; then
    ESPTOOL="esptool"
    echo "  [OK] esptool"
elif command -v esptool.py &>/dev/null; then
    ESPTOOL="esptool.py"
    echo "  [OK] esptool.py"
elif python3 -m esptool version &>/dev/null 2>&1; then
    ESPTOOL="python3 -m esptool"
    echo "  [OK] esptool (via python3 -m esptool)"
else
    echo "  [MISSING] esptool"
    echo "            Install: pip install esptool"
    MISSING=1
fi

if [[ $MISSING -ne 0 ]]; then
    echo
    echo " [ERROR] Install missing tools and run again."
    exit 1
fi
echo

# ===================================================================
#  STEP 1/3 - Compile firmware (arduino-cli)
# ===================================================================
echo "[1/3] Compiling firmware..."

rm -rf "$BUILD_TEMP"
mkdir -p "$BUILD_TEMP"

arduino-cli compile \
    --fqbn "$FQBN" \
    --build-path "$BUILD_TEMP" \
    "$SKETCH_DIR"

[[ -f "$BUILD_TEMP/esplay.ino.bin" ]] || {
    echo "[ERROR] Firmware binary not found: $BUILD_TEMP/esplay.ino.bin"
    exit 1
}
echo "[OK] Firmware compiled."
echo

# ===================================================================
#  STEP 2/3 - SPIFFS image (mkspiffs, bundled with ESP32 core)
# ===================================================================
echo "[2/3] Packing SPIFFS from $DATA_DIR/..."

[[ -d "$DATA_DIR" ]] || {
    echo "[ERROR] data/ folder not found in project root!"
    exit 1
}

"$MKSPIFFS" \
    -c "$DATA_DIR" \
    -b $SPIFFS_BLOCK \
    -p $SPIFFS_PAGE \
    -s $SPIFFS_SIZE \
    "$BUILD_TEMP/spiffs.bin"

echo "[OK] SPIFFS image created ($SPIFFS_SIZE bytes)."
echo

# ===================================================================
#  STEP 3/3 - Merge into single image (esptool merge_bin)
# ===================================================================
echo "[3/3] Merging into esplay_merged.bin..."

mkdir -p "$DIST_DIR"

# Bootloader for ESP32-C3 is at 0x0 (NOT 0x1000 like classic ESP32!)
# SPIFFS offset must match partitions.csv (spiffs row)
$ESPTOOL --chip esp32c3 merge_bin \
    -o "$DIST_DIR/esplay_merged.bin" \
    --flash_mode dio \
    --flash_freq 80m \
    --flash_size 4MB \
    0x0            "$BUILD_TEMP/esplay.ino.bootloader.bin" \
    0x8000         "$BUILD_TEMP/esplay.ino.partitions.bin" \
    0x10000        "$BUILD_TEMP/esplay.ino.bin" \
    $SPIFFS_ADDR   "$BUILD_TEMP/spiffs.bin"

echo "[OK] Merge complete."
echo

SIZE=$(wc -c < "$DIST_DIR/esplay_merged.bin")
echo " ===================================================="
echo "  DONE!"
echo "  Output: $DIST_DIR/esplay_merged.bin"
echo "  Size:   $SIZE bytes"
echo " ===================================================="
echo
echo "  Flash via ESPFlash GUI:"
echo "    Drag $DIST_DIR/esplay_merged.bin into the app and press FLASH"
echo
echo "  Flash via esptool (write to 0x0 - required!):"
echo "    $ESPTOOL --chip esp32c3 write_flash 0x0 $DIST_DIR/esplay_merged.bin"
echo " ===================================================="
echo
