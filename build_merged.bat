@echo off
setlocal EnableDelayedExpansion

pushd "%~dp0"

echo.
echo  [ESPlay] Build esplay_merged.bin
echo  ===================================
echo.

rem ===================================================================
rem  CONFIG  -  keep in sync with firmware/esplay/partitions.csv
rem    spiffs partition: offset=0x290000, size=0x170000 (1507328 bytes)
rem  Uses SPIFFS (not LittleFS) - avoids name_max incompatibility in
rem  joltwallet esp_littlefs (CONFIG_LITTLEFS_OBJ_NAME_LEN=64 vs
rem  mklittlefs LFS_NAME_MAX=255 causes mount failure on core 3.x)
rem ===================================================================
set SPIFFS_ADDR=0x290000
set SPIFFS_SIZE=1507328

set SPIFFS_BLOCK=4096
set SPIFFS_PAGE=256

rem ESP32-C3 Dev Module, USB CDC On Boot=Enabled, Flash=4MB
rem Check options: arduino-cli board details --fqbn esp32:esp32:esp32c3
set FQBN=esp32:esp32:esp32c3:CDCOnBoot=cdc,FlashSize=4M

set SKETCH_DIR=firmware\esplay
set DATA_DIR=data
set BUILD_TEMP=.build_temp
set DIST_DIR=dist

rem ===================================================================
rem  TOOL CHECK
rem ===================================================================
echo [Checking tools]
set MISSING=0

where.exe arduino-cli >nul 2>&1
if errorlevel 1 (
    echo   [MISSING] arduino-cli
    echo             Install: https://arduino.github.io/arduino-cli/installation/
    echo             Then:    arduino-cli core install esp32:esp32
    set MISSING=1
) else (
    echo   [OK] arduino-cli
)

rem mkspiffs is bundled with Arduino ESP32 core - always available after core install
set MKSPIFFS_EXE=
set MKSPIFFS_CORE=%LOCALAPPDATA%\Arduino15\packages\esp32\tools\mkspiffs\0.2.3\mkspiffs.exe
if exist "!MKSPIFFS_CORE!" (
    set MKSPIFFS_EXE=!MKSPIFFS_CORE!
) else (
    where.exe mkspiffs >nul 2>&1
    if not errorlevel 1 set MKSPIFFS_EXE=mkspiffs
)
if not defined MKSPIFFS_EXE (
    echo   [MISSING] mkspiffs
    echo             Run: arduino-cli core install esp32:esp32
    echo             mkspiffs is bundled with the ESP32 core.
    set MISSING=1
) else (
    echo   [OK] mkspiffs  via !MKSPIFFS_EXE!
)

rem Detect esptool: standalone exe, then py launcher, then python
set ESPTOOL_EXE=
where.exe esptool >nul 2>&1
if not errorlevel 1 set ESPTOOL_EXE=esptool
if not defined ESPTOOL_EXE (
    py -m esptool version >nul 2>&1
    if not errorlevel 1 set ESPTOOL_EXE=py -m esptool
)
if not defined ESPTOOL_EXE (
    python -m esptool version >nul 2>&1
    if not errorlevel 1 set ESPTOOL_EXE=python -m esptool
)
if not defined ESPTOOL_EXE (
    echo   [MISSING] esptool
    echo             Install: pip install esptool
    set MISSING=1
) else (
    echo   [OK] esptool  via !ESPTOOL_EXE!
)

if "!MISSING!"=="1" (
    echo.
    echo  [ERROR] Install missing tools and run again.
    popd & exit /b 1
)
echo.

rem ===================================================================
rem  STEP 1/3 - Compile firmware (arduino-cli)
rem ===================================================================
echo [1/3] Compiling firmware...

if exist "!BUILD_TEMP!" rmdir /s /q "!BUILD_TEMP!"
mkdir "!BUILD_TEMP!"

arduino-cli compile ^
  --fqbn "!FQBN!" ^
  --build-path "!BUILD_TEMP!" ^
  "!SKETCH_DIR!"

if errorlevel 1 (
    echo [ERROR] Compilation failed!
    popd & exit /b 1
)

if not exist "!BUILD_TEMP!\esplay.ino.bin" (
    echo [ERROR] Firmware binary not found: !BUILD_TEMP!\esplay.ino.bin
    popd & exit /b 1
)
echo [OK] Firmware compiled.
echo.

rem ===================================================================
rem  STEP 2/3 - SPIFFS image (mkspiffs, bundled with ESP32 core)
rem ===================================================================
echo [2/3] Packing SPIFFS from !DATA_DIR!/...

if not exist "!DATA_DIR!" (
    echo [ERROR] data/ folder not found in project root!
    popd & exit /b 1
)

"!MKSPIFFS_EXE!" ^
  -c "!DATA_DIR!" ^
  -b !SPIFFS_BLOCK! ^
  -p !SPIFFS_PAGE! ^
  -s !SPIFFS_SIZE! ^
  "!BUILD_TEMP!\spiffs.bin"

if errorlevel 1 (
    echo [ERROR] SPIFFS image creation failed!
    popd & exit /b 1
)
echo [OK] SPIFFS image created (!SPIFFS_SIZE! bytes).
echo.

rem ===================================================================
rem  STEP 3/3 - Merge into single image (esptool merge_bin)
rem ===================================================================
echo [3/3] Merging into esplay_merged.bin...

if not exist "!DIST_DIR!" mkdir "!DIST_DIR!"

rem Bootloader for ESP32-C3 is at 0x0 (NOT 0x1000 like classic ESP32!)
rem SPIFFS offset must match partitions.csv (spiffs row)
!ESPTOOL_EXE! --chip esp32c3 merge-bin ^
  -o "!DIST_DIR!\esplay_merged.bin" ^
  --flash-mode dio ^
  --flash-freq 80m ^
  --flash-size 4MB ^
  0x0              "!BUILD_TEMP!\esplay.ino.bootloader.bin" ^
  0x8000           "!BUILD_TEMP!\esplay.ino.partitions.bin" ^
  0x10000          "!BUILD_TEMP!\esplay.ino.bin" ^
  !SPIFFS_ADDR!    "!BUILD_TEMP!\spiffs.bin"

if errorlevel 1 (
    echo [ERROR] Merge failed!
    popd & exit /b 1
)
echo [OK] Merge complete.
echo.

rem ===================================================================
rem  DONE
rem ===================================================================
for %%F in ("!DIST_DIR!\esplay_merged.bin") do set BUILD_SIZE=%%~zF
echo  ====================================================
echo   DONE^^!
echo   Output: !DIST_DIR!\esplay_merged.bin
echo   Size:   !BUILD_SIZE! bytes
echo  ====================================================
echo.
echo   Flash via ESPFlash GUI:
echo     Drag !DIST_DIR!\esplay_merged.bin into the app and press FLASH
echo.
echo   Flash via esptool ^(write to 0x0^):
echo     !ESPTOOL_EXE! --chip esp32c3 write-flash 0x0 !DIST_DIR!\esplay_merged.bin
echo  ====================================================

popd
endlocal
