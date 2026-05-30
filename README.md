# ESPlay

ESP32 раздаёт ретро-игры по Wi-Fi. Подключаешься телефоном — играешь прямо в браузере. Интернет не нужен.

<table>
  <tr>
    <td align="center"><img src="screenshots/menu.png" width="140"/><br><sub>Меню</sub></td>
    <td align="center"><img src="screenshots/nes.png" width="140"/><br><sub>NES</sub></td>
    <td align="center"><img src="screenshots/sokoban.png" width="140"/><br><sub>Sokoban</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="screenshots/tetris.png" width="140"/><br><sub>Tetris</sub></td>
    <td align="center"><img src="screenshots/breakout.png" width="140"/><br><sub>Breakout</sub></td>
    <td align="center"><img src="screenshots/snake.png" width="140"/><br><sub>Snake</sub></td>
  </tr>
</table>

---

## Игры

Snake · Tetris · Breakout · Frogger · Sokoban · NES homebrew

Управление — свайп или D-pad на экране. NES — экранный геймпад.

## Железо

ESP32 · RISC-V 160 MHz · 4 MB Flash · Wi-Fi 2.4 GHz · USB-C

---

## Готовая прошивка

Плата: **ESP32-C3** (4 MB Flash)

[**Скачать esplay_merged.bin**](dist/esplay_merged.bin)

```bash
esptool --chip esp32c3 write_flash 0x0 esplay_merged.bin
```

## Собрать самому

```bash
# 1. Собрать образ
build_merged.bat          # Windows
./build_merged.sh         # Linux / macOS

# 2. Залить на плату
esptool --chip esp32c3 write_flash 0x0 dist/esplay_merged.bin
```

Нужны: `arduino-cli`, `mklittlefs`, `esptool` (`pip install esptool`).

## Подключиться

1. Wi-Fi → **ESPlay** (без пароля)
2. Браузер → `http://192.168.4.1`

---

## Лицензии

Прошивка — MIT · Игры (straker) — CC0 · jsnes — MIT · Pong ROM — zlib
