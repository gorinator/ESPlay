#!/usr/bin/env bash
set -euo pipefail

# Перейти в корень проекта (папку, где лежит этот скрипт)
cd "$(dirname "$0")"

echo
echo " [ESPlay] Сборка esplay_merged.bin"
echo " ====================================="
echo

# ═══════════════════════════════════════════════════════════════════
#   КОНФИГУРАЦИЯ
#   Синхронизировано с firmware/esplay/partitions.csv
#     spiffs: offset=0x290000, size=0x170000 (1507328 байт)
# ═══════════════════════════════════════════════════════════════════
LITTLEFS_ADDR=0x290000
LITTLEFS_SIZE=1507328

# Параметры LittleFS для ESP32 (стандарт: block=4096, page=256)
LFS_BLOCK=4096
LFS_PAGE=256

# FQBN платы: ESP32-C3 Dev Module, USB CDC On Boot=Enabled, Flash=4MB
# Для просмотра всех опций: arduino-cli board details --fqbn esp32:esp32:esp32c3
FQBN="esp32:esp32:esp32c3:CDCOnBoot=cdc,FlashSize=4M"

# Пути
SKETCH_DIR="firmware/esplay"
DATA_DIR="data"
BUILD_TEMP=".build_temp"
DIST_DIR="dist"

# ═══════════════════════════════════════════════════════════════════
#   ПРОВЕРКА ИНСТРУМЕНТОВ
# ═══════════════════════════════════════════════════════════════════
echo "[Проверка инструментов]"
MISSING=0

if ! command -v arduino-cli &>/dev/null; then
    echo "  [!] arduino-cli не найден"
    echo "      Установи: https://arduino.github.io/arduino-cli/installation/"
    echo "      Затем:    arduino-cli core install esp32:esp32"
    MISSING=1
else
    echo "  [OK] arduino-cli"
fi

if ! command -v mklittlefs &>/dev/null; then
    echo "  [!] mklittlefs не найден"
    echo "      Скачай: https://github.com/earlephilhower/mklittlefs/releases"
    echo "      Добавь в PATH или положи рядом со скриптом"
    MISSING=1
else
    echo "  [OK] mklittlefs"
fi

# Ищем esptool в порядке приоритета
ESPTOOL=""
if command -v esptool &>/dev/null; then
    ESPTOOL="esptool"
    echo "  [OK] esptool"
elif command -v esptool.py &>/dev/null; then
    ESPTOOL="esptool.py"
    echo "  [OK] esptool.py"
elif python3 -m esptool version &>/dev/null 2>&1; then
    ESPTOOL="python3 -m esptool"
    echo "  [OK] esptool (через python3 -m esptool)"
else
    echo "  [!] esptool не найден"
    echo "      Установи: pip install esptool"
    MISSING=1
fi

if [[ $MISSING -ne 0 ]]; then
    echo
    echo " [ERR] Установи недостающие инструменты и запусти скрипт снова."
    exit 1
fi
echo

# ═══════════════════════════════════════════════════════════════════
#   ШАГ 1/4 — Сборка прошивки (arduino-cli)
# ═══════════════════════════════════════════════════════════════════
echo "[1/4] Компиляция прошивки..."

rm -rf "$BUILD_TEMP"
mkdir -p "$BUILD_TEMP"

arduino-cli compile \
    --fqbn "$FQBN" \
    --build-path "$BUILD_TEMP" \
    "$SKETCH_DIR"

[[ -f "$BUILD_TEMP/esplay.ino.bin" ]] || {
    echo "[ERR] Файл прошивки не найден: $BUILD_TEMP/esplay.ino.bin"
    exit 1
}
echo "[OK] Прошивка скомпилирована."
echo

# ═══════════════════════════════════════════════════════════════════
#   ШАГ 2/4 — Образ LittleFS (mklittlefs)
# ═══════════════════════════════════════════════════════════════════
echo "[2/4] Упаковка LittleFS из $DATA_DIR/..."

[[ -d "$DATA_DIR" ]] || {
    echo "[ERR] Папка data/ не найдена в корне проекта!"
    exit 1
}

mklittlefs \
    -c "$DATA_DIR" \
    -b $LFS_BLOCK \
    -p $LFS_PAGE \
    -s $LITTLEFS_SIZE \
    "$BUILD_TEMP/littlefs.bin"

echo "[OK] LittleFS образ создан ($LITTLEFS_SIZE байт)."
echo

# ═══════════════════════════════════════════════════════════════════
#   ШАГ 3/4 — Слияние в единый образ (esptool merge_bin)
# ═══════════════════════════════════════════════════════════════════
echo "[3/4] Слияние в esplay_merged.bin..."

mkdir -p "$DIST_DIR"

# Bootloader ESP32-C3 — адрес 0x0 (не 0x1000, как у ESP32 classic!)
# LittleFS — адрес $LITTLEFS_ADDR (из partitions.csv, раздел spiffs)
# Итоговый образ заливается на 0x0 — всё уже на нужных смещениях
$ESPTOOL --chip esp32c3 merge_bin \
    -o "$DIST_DIR/esplay_merged.bin" \
    --flash_mode dio \
    --flash_freq 80m \
    --flash_size 4MB \
    0x0             "$BUILD_TEMP/esplay.ino.bootloader.bin" \
    0x8000          "$BUILD_TEMP/esplay.ino.partitions.bin" \
    0x10000         "$BUILD_TEMP/esplay.ino.bin" \
    $LITTLEFS_ADDR  "$BUILD_TEMP/littlefs.bin"

echo "[OK] Слияние завершено."
echo

# ═══════════════════════════════════════════════════════════════════
#   ШАГ 4/4 — Готово
# ═══════════════════════════════════════════════════════════════════
SIZE=$(wc -c < "$DIST_DIR/esplay_merged.bin")

echo " ===================================================="
echo "  Готово!"
echo "  Файл: $DIST_DIR/esplay_merged.bin"
echo "  Размер: $SIZE байт"
echo " ===================================================="
echo
echo "  Прошивка через ESPFlash GUI:"
echo "    Перетащи $DIST_DIR/esplay_merged.bin в окно приложения"
echo "    и нажми FLASH"
echo
echo "  Прошивка через esptool (адрес 0x0 — обязательно!):"
echo "    $ESPTOOL --chip esp32c3 write_flash 0x0 $DIST_DIR/esplay_merged.bin"
echo " ===================================================="
echo
