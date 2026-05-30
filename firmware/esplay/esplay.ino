/*
 * ESPlay — ретро-игровая консоль на базе ESP32-C3
 *
 * Функции:
 *   · Wi-Fi точка доступа (AP mode)
 *   · Веб-сервер — раздаёт файлы из LittleFS потоком (без загрузки в RAM)
 *   · DNS captive portal — телефон сам открывает браузер при подключении
 *   · Поддержка gzip-файлов (экономия флеша)
 *
 * Библиотека сервера: WebServer (встроена в ESP32 Arduino core v2+).
 * Причина выбора вместо ESPAsyncWebServer: нулевые внешние зависимости,
 * стабильна, не требует FreeRTOS-задач. ESPAsyncWebServer даёт прирост
 * при 10+ одновременных соединениях — для консоли с одним игроком это
 * избыточно и добавляет сложность отладки.
 *
 * ─── КАК ЗАЛИТЬ data/ В ФЛЕШ ────────────────────────────────────────
 *
 *  Arduino IDE 1.x:
 *    1. Скачай плагин: https://github.com/me-no-dev/arduino-esp32fs-plugin
 *    2. Распакуй в <Arduino>/tools/ESP32FS/tool/esp32fs.jar
 *    3. Перезапусти IDE
 *    4. Tools → "ESP32 LittleFS Data Upload"
 *
 *  Arduino IDE 2.x:
 *    1. Скачай VSIX: https://github.com/earlephilhower/arduino-littlefs-upload
 *    2. Ctrl+Shift+P → "Upload LittleFS to Pico/ESP8266/ESP32"
 *
 *  PlatformIO (platformio.ini):
 *    board_build.filesystem = littlefs
 *    Команда: pio run -t uploadfs
 *
 *  Важно: перед заливкой данных закрой Serial Monitor!
 *  Папка data/ должна находиться рядом с esplay.ino
 *
 * ─── НАСТРОЙКИ ПЛАТЫ В ARDUINO IDE ─────────────────────────────────
 *  Board:              ESP32C3 Dev Module
 *  USB CDC On Boot:    Enabled   ← обязательно для Serial по USB-C
 *  Flash Size:         4MB (32Mb)
 *  Partition Scheme:   Default 4MB with spiffs  (или minimal spiffs)
 *  Upload Speed:       921600
 *
 * Лицензия: MIT
 */

#include <WiFi.h>
#include <DNSServer.h>
#include <WebServer.h>
#include <SPIFFS.h>
#define LittleFS SPIFFS

// ═══════════════════════════════════════════════════════════
//   НАСТРОЙКИ — меняй здесь, не трогай код ниже
// ═══════════════════════════════════════════════════════════
const char*     AP_SSID     = "ESPlay";
const char*     AP_PASSWORD = "";              // "" = открытая сеть
const IPAddress AP_IP(192, 168, 4, 1);
const IPAddress AP_SUBNET(255, 255, 255, 0);
const uint16_t  HTTP_PORT   = 80;
const uint8_t   DNS_PORT    = 53;
// ═══════════════════════════════════════════════════════════

DNSServer  dnsServer;
WebServer  webServer(HTTP_PORT);

// ─── MIME-типы по расширению ─────────────────────────────────────────
String getMime(const String& path) {
  if (path.endsWith(".html") || path.endsWith(".htm"))
    return "text/html; charset=utf-8";
  if (path.endsWith(".css"))  return "text/css";
  if (path.endsWith(".js"))   return "application/javascript";
  if (path.endsWith(".json")) return "application/json";
  if (path.endsWith(".png"))  return "image/png";
  if (path.endsWith(".jpg") || path.endsWith(".jpeg")) return "image/jpeg";
  if (path.endsWith(".gif"))  return "image/gif";
  if (path.endsWith(".svg"))  return "image/svg+xml";
  if (path.endsWith(".ico"))  return "image/x-icon";
  if (path.endsWith(".nes"))  return "application/octet-stream";
  if (path.endsWith(".wasm")) return "application/wasm";
  return "text/plain";
}

// ─── Потоковая отдача файла из LittleFS (не грузит файл в RAM) ───────
bool serveFile(const String& path) {
  // Сначала ищем gzip-версию — меньше передавать по Wi-Fi
  String gzPath = path + ".gz";
  if (LittleFS.exists(gzPath)) {
    File f = LittleFS.open(gzPath, "r");
    if (f) {
      webServer.sendHeader("Content-Encoding", "gzip");
      webServer.sendHeader("Cache-Control", "public, max-age=3600");
      webServer.streamFile(f, getMime(path));
      f.close();
      return true;
    }
  }

  if (!LittleFS.exists(path)) return false;

  File f = LittleFS.open(path, "r");
  if (!f) return false;

  webServer.sendHeader("Cache-Control", "public, max-age=3600");
  webServer.streamFile(f, getMime(path));
  f.close();
  return true;
}

// ─── ROM API ─────────────────────────────────────────────────────────

File   _uf;    // файл текущей загрузки
String _up;    // путь к нему (пусто → ошибка)
String _upErr; // причина ошибки для ответа

// Нормализует имя файла: URL-decode, убирает опасные символы,
// обрезает до 20 символов чтобы полный путь /nes/roms/XX... ≤ 30 < 31 (лимит SPIFFS)
String romSafeName(const String& raw) {
  // URL-decode (%XX → char)
  String s;
  for (int i = 0; i < (int)raw.length(); i++) {
    if (raw[i] == '%' && i + 2 < (int)raw.length()) {
      int hi = 0, lo = 0;
      char h = raw[i+1], l = raw[i+2];
      hi = (h>='0'&&h<='9') ? h-'0' : (h>='a'&&h<='f') ? h-'a'+10 : (h>='A'&&h<='F') ? h-'A'+10 : -1;
      lo = (l>='0'&&l<='9') ? l-'0' : (l>='a'&&l<='f') ? l-'a'+10 : (l>='A'&&l<='F') ? l-'A'+10 : -1;
      if (hi >= 0 && lo >= 0) { s += (char)(hi*16 + lo); i += 2; continue; }
    }
    s += raw[i];
  }

  // Оставляем: буквы, цифры, точку, дефис, подчёркивание
  // Пробелы и ()[] → подчёркивание (без дублей)
  String clean;
  for (unsigned i = 0; i < s.length(); i++) {
    char c = s[i];
    if ((c>='a'&&c<='z')||(c>='A'&&c<='Z')||(c>='0'&&c<='9')||c=='.'||c=='-'||c=='_') {
      clean += c;
    } else if (c==' '||c=='('||c==')'||c=='['||c==']') {
      if (clean.length() && clean[clean.length()-1] != '_') clean += '_';
    }
  }

  // Убираем точки в начале и подчёркивания на конце (перед расширением)
  while (clean.length() && clean[0] == '.') clean = clean.substring(1);

  // Обрезаем: база ≤ 16 символов + ".nes" = 20 → путь ≤ 30 символов
  if (!clean.endsWith(".nes")) return "";
  String base = clean.substring(0, clean.length() - 4);
  while (base.length() && base[base.length()-1] == '_') base = base.substring(0, base.length()-1);
  if (base.length() > 16) base = base.substring(0, 16);
  while (base.length() && base[base.length()-1] == '_') base = base.substring(0, base.length()-1);
  if (base.length() == 0) return "";
  return base + ".nes";
}


// GET /api/roms — JSON-список .nes файлов из /nes/roms/
void handleListRoms() {
  String json = "[";
  bool first = true;
  File root = SPIFFS.open("/nes/roms");
  if (root && root.isDirectory()) {
    File f = root.openNextFile();
    while (f) {
      if (!f.isDirectory()) {
        String n = String(f.name());
        int sl = n.lastIndexOf('/');
        if (sl >= 0) n = n.substring(sl + 1);
        if (n.endsWith(".nes")) {
          if (!first) json += ',';
          first = false;
          String d = n.substring(0, n.length() - 4);
          json += "{\"name\":\"" + d + "\",\"path\":\"/nes/roms/" + n + "\"}";
        }
      }
      f.close();
      f = root.openNextFile();
    }
    root.close();
  }
  json += "]";
  webServer.sendHeader("Cache-Control", "no-cache");
  webServer.send(200, "application/json", json);
}

// Приём файла по чанкам (вызывается WebServer автоматически)
void handleUploadChunk() {
  HTTPUpload& up = webServer.upload();
  if (up.status == UPLOAD_FILE_START) {
    _up = ""; _upErr = "";

    // Убираем путь (мобильные браузеры иногда шлют полный путь)
    String raw = up.filename;
    raw.replace("\\", "/");
    int sl = raw.lastIndexOf('/');
    if (sl >= 0) raw = raw.substring(sl + 1);

    Serial.printf("[UPLOAD] raw: '%s'\n", raw.c_str());

    String name = romSafeName(raw);
    if (name.length() == 0) {
      _upErr = "bad filename: " + raw;
      Serial.printf("[UPLOAD] rejected: '%s'\n", raw.c_str());
      return;
    }

    _up = "/nes/roms/" + name;
    Serial.printf("[UPLOAD] -> %s\n", _up.c_str());
    _uf = SPIFFS.open(_up, FILE_WRITE);
    if (!_uf) {
      _upErr = "fs error";
      Serial.printf("[UPLOAD] SPIFFS open failed (path len=%d)\n", _up.length());
      _up = "";
    }
  } else if (up.status == UPLOAD_FILE_WRITE) {
    if (_uf) _uf.write(up.buf, up.currentSize);
  } else if (up.status == UPLOAD_FILE_END) {
    if (_uf) { _uf.close(); Serial.printf("[UPLOAD] done %u B\n", (unsigned)up.totalSize); }
  } else if (up.status == UPLOAD_FILE_ABORTED) {
    if (_uf) { _uf.close(); if (_up.length()) SPIFFS.remove(_up); _up = ""; }
    _upErr = "aborted";
  }
}

// POST /api/upload — финальный ответ
void handleUploadDone() {
  if (_uf) _uf.close();
  if (_up.length()) {
    webServer.send(200, "application/json", "{\"ok\":true}");
  } else {
    String body = "{\"ok\":false,\"error\":\"" + _upErr + "\"}";
    webServer.send(400, "application/json", body);
  }
}

// DELETE /api/roms?name=file.nes
void handleDeleteRom() {
  String name = webServer.arg("name");
  if (name.isEmpty() || name.indexOf('/') >= 0 || !name.endsWith(".nes")) {
    webServer.send(400, "application/json", "{\"ok\":false}"); return;
  }
  bool ok = SPIFFS.remove("/nes/roms/" + name);
  webServer.send(ok ? 200 : 404, "application/json", ok ? "{\"ok\":true}" : "{\"ok\":false}");
}

// ─── Captive portal: редирект любого URL на главную ──────────────────
void captiveRedirect() {
  webServer.sendHeader("Location",
    String("http://") + AP_IP.toString() + "/", true);
  webServer.send(302, "text/plain", "");
}

// ─── Основной обработчик: ищет файл в LittleFS ───────────────────────
void handleRequest() {
  String path = webServer.uri();

  // Убрать query string
  int q = path.indexOf('?');
  if (q >= 0) path = path.substring(0, q);

  // Убрать пустой путь / корень
  if (path == "/" || path.isEmpty()) path = "/index.html";

  if (!serveFile(path)) {
    webServer.send(404, "text/html; charset=utf-8",
      F("<!DOCTYPE html><html><head>"
        "<meta charset='UTF-8'>"
        "<meta name='viewport' content='width=device-width,initial-scale=1'>"
        "<style>"
        "body{background:#0a0a0f;color:#00ff41;font-family:'Courier New',monospace;"
        "display:flex;flex-direction:column;align-items:center;justify-content:center;"
        "height:100vh;margin:0;gap:16px}"
        "h1{font-size:3rem;text-shadow:0 0 20px #00ff41}"
        "a{color:#00e5ff;text-decoration:none;border:1px solid #00e5ff;padding:8px 20px}"
        "</style></head><body>"
        "<h1>404</h1>"
        "<p>Файл не найден</p>"
        "<a href='/'>← МЕНЮ</a>"
        "</body></html>"));
  }
}

// ─── Вывод содержимого LittleFS в Serial для отладки ─────────────────
void listDir(const char* dirPath, int depth) {
  File dir = LittleFS.open(dirPath);
  if (!dir || !dir.isDirectory()) return;

  File entry = dir.openNextFile();
  while (entry) {
    for (int i = 0; i < depth * 2; i++) Serial.print(' ');
    if (entry.isDirectory()) {
      Serial.printf("[%s/]\n", entry.name());
      // Рекурсивный обход подпапки
      String sub = String(dirPath);
      if (!sub.endsWith("/")) sub += "/";
      sub += entry.name();
      listDir(sub.c_str(), depth + 1);
    } else {
      Serial.printf("%-32s %6u B\n", entry.name(), (unsigned)entry.size());
    }
    entry = dir.openNextFile();
  }
  dir.close();
}

// ─── setup ───────────────────────────────────────────────────────────
void setup() {
  Serial.begin(115200);
  delay(600);   // ждём инициализации USB CDC (ESP32-C3 нативный USB)

  Serial.println(F("\n╔══════════════════════════════╗"));
  Serial.println(F("║   ESPlay v1.0  |  ESP32-C3   ║"));
  Serial.println(F("╚══════════════════════════════╝\n"));

  // ── LittleFS ──────────────────────────────────────────────────────
  if (!LittleFS.begin(false)) {
    Serial.println(F("[!] LittleFS не смонтирована. Пробую форматировать..."));
    if (!LittleFS.begin(true)) {
      Serial.println(F("[ERR] LittleFS недоступна!"));
      Serial.println(F("      Залей данные: Tools → ESP32 LittleFS Data Upload"));
    } else {
      Serial.println(F("[OK] LittleFS отформатирована (данные нужно залить заново)"));
    }
  } else {
    Serial.println(F("[OK] LittleFS смонтирована"));

    // Размер файловой системы
    size_t total = LittleFS.totalBytes();
    size_t used  = LittleFS.usedBytes();
    Serial.printf("     Использовано: %u / %u байт (%.1f%%)\n",
                  (unsigned)used, (unsigned)total,
                  total ? 100.0f * used / total : 0.0f);

    Serial.println(F("     Файлы:"));
    listDir("/", 1);
    Serial.println();
  }

  // ── Wi-Fi точка доступа ───────────────────────────────────────────
  WiFi.mode(WIFI_AP);
  WiFi.softAPConfig(AP_IP, AP_IP, AP_SUBNET);

  bool apOk = (strlen(AP_PASSWORD) == 0)
    ? WiFi.softAP(AP_SSID)
    : WiFi.softAP(AP_SSID, AP_PASSWORD);

  if (apOk) {
    Serial.printf("[OK] AP запущена: SSID=\"%s\"", AP_SSID);
    if (strlen(AP_PASSWORD)) Serial.printf("  пароль=\"%s\"", AP_PASSWORD);
    else Serial.print("  (открытая сеть)");
    Serial.printf("  IP=%s\n", AP_IP.toString().c_str());
  } else {
    Serial.println(F("[ERR] Не удалось запустить AP!"));
  }

  // ── DNS captive portal ────────────────────────────────────────────
  // Резолвит ВСЕ домены на наш IP — телефон видит captive portal
  dnsServer.start(DNS_PORT, "*", AP_IP);
  Serial.println(F("[OK] DNS captive portal запущен"));

  // ── Маршруты captive portal ───────────────────────────────────────
  // Android (Chrome, AOSP)
  webServer.on("/generate_204",               captiveRedirect);
  webServer.on("/gen_204",                    captiveRedirect);
  // Windows NCSI
  webServer.on("/connecttest.txt",            captiveRedirect);
  webServer.on("/ncsi.txt",                   captiveRedirect);
  webServer.on("/redirect",                   captiveRedirect);
  // Apple iOS / macOS
  webServer.on("/hotspot-detect.html",        captiveRedirect);
  webServer.on("/library/test/success.html",  captiveRedirect);
  webServer.on("/canonical.html",             captiveRedirect);
  webServer.on("/success.txt",                captiveRedirect);
  // Firefox
  webServer.on("/firefox-detect",             captiveRedirect);

  // ROM API
  webServer.on("/api/roms",   HTTP_GET,    handleListRoms);
  webServer.on("/api/roms",   HTTP_DELETE, handleDeleteRom);
  webServer.on("/api/upload", HTTP_POST,   handleUploadDone, handleUploadChunk);

  // Все остальные запросы → файлы из LittleFS
  webServer.onNotFound(handleRequest);
  webServer.begin();

  Serial.printf("[OK] Веб-сервер запущен на порту %d\n", HTTP_PORT);
  Serial.println(F("\n════════════════════════════════"));
  Serial.printf("  Подключись к Wi-Fi: \"%s\"\n", AP_SSID);
  Serial.printf("  Открывай браузер:   http://%s/\n",
                AP_IP.toString().c_str());
  Serial.println(F("════════════════════════════════\n"));
}

// ─── loop ────────────────────────────────────────────────────────────
void loop() {
  dnsServer.processNextRequest();
  webServer.handleClient();
}
