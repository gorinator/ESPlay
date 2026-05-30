# ESPlay

Автономная ретро-игровая консоль на базе ESP32-C3.

Плата поднимает Wi-Fi точку доступа и раздаёт HTML5-игры прямо с флеша.
Подключаешься телефоном к сети `ESPlay`, открываешь браузер — и играешь
в ретро-игры офлайн. Интернет не нужен.

```
Телефон (браузер)  ←── Wi-Fi AP ──→  ESP32-C3
                                           │
                                    LittleFS (4 MB)
                                           │
                              HTML5-игры + NES-эмулятор
```

## Железо

| Параметр | Значение |
|---|---|
| Плата | ESP32-C3 SuperMini (HW-466AB) |
| Чип | ESP32-C3, одноядерный RISC-V 160 MHz |
| Флеш | 4 MB |
| USB | USB-C (нативный USB ESP32-C3, без CH340) |
| Wi-Fi | 802.11 b/g/n 2.4 GHz |

## Игры

| Игра | Управление | Лицензия |
|---|---|---|
| Snake | Свайп / D-pad | CC0 (straker) |
| Tetris | Кнопки / свайп | CC0 (straker) — в разработке |
| Breakout | Слайдер пальцем | CC0 (straker) — в разработке |
| Frogger | Свайп / D-pad | CC0 (straker) — в разработке |
| Sokoban | Свайп / D-pad | CC0 (straker) — в разработке |
| NES homebrew | Экранный геймпад | jsnes (MIT) — в разработке |

> **Лицензионная чистота:** в репозитории только CC0 и MIT контент.
> Никаких коммерческих ROM'ов Nintendo/Sega — это юридически запрещено.

---

## Сборка прошивки

Скрипты `build_merged.bat` (Windows) и `build_merged.sh` (Linux/macOS) собирают всё одной командой:
компилируют прошивку, упаковывают файловую систему LittleFS и склеивают их в единый образ.

### Требуемые инструменты

| Инструмент | Установка |
|---|---|
| **arduino-cli** | [arduino.github.io/arduino-cli](https://arduino.github.io/arduino-cli/installation/) |
| **mklittlefs** | [github.com/earlephilhower/mklittlefs/releases](https://github.com/earlephilhower/mklittlefs/releases) — скачай и добавь в PATH |
| **esptool** | `pip install esptool` |

После установки arduino-cli нужно один раз установить ESP32 core:
```
arduino-cli core install esp32:esp32
```

### Запуск

```cmd
rem Windows (из корня репозитория):
build_merged.bat
```

```bash
# Linux / macOS:
chmod +x build_merged.sh && ./build_merged.sh
```

На выходе: **`dist/esplay_merged.bin`** — единый образ для прошивки на адрес `0x0`.

Скрипт автоматически сообщит, если какой-то инструмент не найден, и подскажет как его установить.

---

## Установка

### 1. Arduino IDE

Нужна **Arduino IDE 2.x** (рекомендуется) или 1.8.x.

**Установить пакет ESP32:**

1. Открой `File → Preferences`
2. В поле _Additional Boards Manager URLs_ добавь:
   ```
   https://raw.githubusercontent.com/espressif/arduino-esp32/gh-pages/package_esp32_index.json
   ```
3. Открой `Tools → Board → Boards Manager`
4. Найди `esp32 by Espressif Systems`, установи версию **2.x** или новее

### 2. Настройки платы

`Tools` → выбери следующие параметры:

| Параметр | Значение |
|---|---|
| Board | **ESP32C3 Dev Module** |
| USB CDC On Boot | **Enabled** ← важно для Serial по USB-C |
| Flash Size | 4MB (32Mb) |
| Partition Scheme | Default 4MB with spiffs |
| Upload Speed | 921600 |
| Port | Выбери нужный COM-порт |

> **Для ESP32-C3 SuperMini:** если COM-порт не появляется в системе —
> нажми и удерживай кнопку BOOT на плате, подключи USB, затем отпусти.
> На Windows может понадобиться драйвер WinUSB через Zadig.

---

## Прошивка

### Через ESPFlash GUI (рекомендуется — один клик)

1. Собери образ командой `build_merged.bat` (см. раздел выше) — получишь `dist/esplay_merged.bin`
2. Открой **ESPFlash GUI**
3. Перетащи `dist/esplay_merged.bin` в окно приложения
4. Нажми **FLASH**

> **Важно:** merged-образ заливается на адрес **`0x0`** — это уже настроено в ESPFlash GUI
> по умолчанию. Загрузчик, таблица разделов, прошивка и файловая система LittleFS
> упакованы в один файл по правильным смещениям.

Или вручную через esptool:
```
esptool --chip esp32c3 write_flash 0x0 dist/esplay_merged.bin
```

---

### Через Arduino IDE (пошагово, для разработки)

### Шаг 1: Загрузить прошивку

1. Открой `firmware/esplay/esplay.ino` в Arduino IDE
2. Подключи ESP32-C3 по USB-C
3. Нажми кнопку **Upload** (→) или `Ctrl+U`
4. Открой `Tools → Serial Monitor`, установи скорость **115200**
5. Дождись вывода:
   ```
   [!] LittleFS не смонтирована. Пробую форматировать...
   [OK] LittleFS отформатирована (данные нужно залить заново)
   [OK] AP запущена: SSID="ESPlay"  (открытая сеть)  IP=192.168.4.1
   ```

### Шаг 2: Установить плагин для заливки данных

**Arduino IDE 2.x:**

1. Скачай VSIX-плагин:
   `https://github.com/earlephilhower/arduino-littlefs-upload/releases`
2. В VS Code / Arduino IDE 2: `Ctrl+Shift+P` →
   _"Extensions: Install from VSIX"_
3. После установки: `Ctrl+Shift+P` →
   _"Upload LittleFS to Pico/ESP8266/ESP32"_

**Arduino IDE 1.x:**

1. Скачай: `https://github.com/me-no-dev/arduino-esp32fs-plugin/releases`
2. Распакуй в `<Документы>/Arduino/tools/ESP32FS/tool/esp32fs.jar`
3. Перезапусти IDE
4. `Tools → ESP32 LittleFS Data Upload`

> **Важно:** папка `data/` должна находиться в той же директории,
> что и `esplay.ino`. Структура:
> ```
> esplay/
> ├── esplay.ino
> └── data/          ← эта папка
>     ├── index.html
>     ├── style.css
>     └── games/
>         └── snake.html
>         └── ...
> ```
> Но т.к. в этом репо `data/` лежит в корне, а не рядом с `.ino`,
> **скопируй** `data/` внутрь `firmware/esplay/` перед заливкой.

### Шаг 3: Залить данные (data/) в LittleFS

1. Убедись, что Serial Monitor **закрыт**
2. Запусти плагин (см. шаг 2)
3. Дождись `[LittleFS] Upload complete`
4. Перезагрузи ESP32 (нажми RESET или переподключи USB)
5. В Serial Monitor увидишь список файлов:
   ```
   [OK] LittleFS смонтирована
        Использовано: 45231 / 1441792 байт (3.1%)
        Файлы:
          index.html    12450 B
          style.css      1820 B
         [games/]
          snake.html    14200 B
          ...
   ```

---

## Подключение с телефона

1. Открой **Wi-Fi настройки** на телефоне
2. Найди сеть **ESPlay** и подключись (без пароля)
3. Телефон должен автоматически предложить открыть браузер
   (captive portal). Если не предложил — открой браузер вручную
4. Если браузер показывает ошибку — введи адрес вручную:
   ```
   http://192.168.4.1/
   ```
5. Откроется главное меню с выбором игр

> **Совет:** добавь `http://192.168.4.1/` в закладки браузера —
> при следующем подключении к ESPlay открывай одним тапом.

---

## Структура проекта

```
ESPlay/
├── LICENSE                       MIT (свой код) + CC0/MIT (игры)
├── README.md
├── build_merged.bat              Сборка esplay_merged.bin (Windows)
├── build_merged.sh               Сборка esplay_merged.bin (Linux/macOS)
├── dist/
│   └── esplay_merged.bin         Готовый образ для прошивки (генерируется)
├── firmware/
│   └── esplay/
│       ├── esplay.ino            Прошивка Arduino
│       └── partitions.csv        Таблица разделов (Default 4MB with spiffs)
└── data/                         Содержимое LittleFS
    ├── index.html                Главное меню
    ├── style.css                 Общие стили
    ├── games/
    │   ├── LICENSE-CC0.txt       Лицензия CC0 для игр straker
    │   ├── snake.html            Snake (готово, тачскрин)
    │   ├── tetris.html           Tetris (в разработке)
    │   ├── breakout.html         Breakout (в разработке)
    │   ├── frogger.html          Frogger (в разработке)
    │   └── sokoban.html          Sokoban (в разработке)
    └── nes/
        ├── player.html           NES-плеер (в разработке)
        ├── jsnes.min.js          ← скачай отдельно (MIT)
        └── roms/
            └── *.nes             ← только homebrew CC0/MIT ROM'ы
```

### Добавить jsnes

```bash
# Скачай минифицированный jsnes (MIT license):
# https://github.com/bfirsh/jsnes — собери сам или найди cdn.jsdelivr.net
# Положи файл в: data/nes/jsnes.min.js
# Не забудь также добавить: data/nes/LICENSE-JSNES.txt
```

### Добавить NES homebrew ROM

Ищи бесплатные homebrew ROM'ы с явной CC0/MIT лицензией:
- `nesdev.org/wiki/Homebrew_games`
- `itch.io` (фильтр: NES, CC0/Free)

Клади `.nes` файлы в `data/nes/roms/`.

---

## Экономия флеша (gzip)

Прошивка поддерживает gzip-файлы прозрачно. Если положишь рядом с файлом
его `.gz`-версию, сервер отдаст сжатую версию с заголовком `Content-Encoding: gzip`.

```bash
# Сжать все файлы data/ перед заливкой:
gzip -k -9 data/games/snake.html   # создаст snake.html.gz
```

Для больших JS-файлов (jsnes.min.js ~100 KB) это даёт ~60–70% экономии.

---

## Настройка Wi-Fi

В начале `esplay.ino` есть константы:

```cpp
const char* AP_SSID     = "ESPlay";   // имя сети
const char* AP_PASSWORD = "";         // "" = открытая сеть
```

Чтобы добавить пароль (минимум 8 символов для WPA2):
```cpp
const char* AP_PASSWORD = "мойпароль";
```

---

## Лицензии

| Компонент | Автор | Лицензия |
|---|---|---|
| Прошивка, меню, UI | ESPlay Contributors | MIT |
| HTML5-игры | straker | CC0 1.0 (Public Domain) |
| jsnes | Ben Firshman et al. | MIT |
| Homebrew ROM'ы | Разные авторы | CC0/MIT (проверяй каждый) |
