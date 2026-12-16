// RESPALDO CON ESP32 DEVKIT (la placa grande, ESP32 clásico) - G5, James Velásquez, 15 dic 2026.
// Es el mismo programa de ../../esp32c3/mando_c3/mando_c3.ino: solo cambian los pines, se usa
// la UART2 y se quita la lectura de temperatura, que el ESP32 clásico no tiene.
// Conexiones con el zócalo de la C3 en la PCB v1 (README del mando, sección 8.6):
//   hueco 0 -> D34 (X)   hueco 1 -> D35 (Y)   hueco 10 -> D27 (click)   hueco 3V3 -> 3V3
//   hueco GND -> GND     hueco 20 -> D16 (RX2) hueco 21 -> D17 (TX2)
//   RX0, TX0 y VIN quedan sin nada: RX0 y TX0 son los del USB.
// Placa en el IDE: "ESP32 Dev Module". Estado: compila; en la prueba del 15 de diciembre no se
// logró ver al jugador 2 en la consola (sección 8.3), así que este respaldo no está comprobado.
// Copia de Grupos/G1/mandos/esp32/esp32c3_mando/esp32c3_mando.ino (commit e2d4b36 del repositorio, 2026-11-30).
// Dos cambios del G5, marcados «Cambio del G5»: la radio transmite con menos potencia
// (8,5 dBm, menos corriente y menos calor en la Super Mini) y la línea de estado
// muestra la temperatura del chip.
// -----------------------------------------------------------------------------
// G1 - ESP32-C3 SUPER MINI DEL MANDO
//
// Pines (issue #21, una sola ESP32-C3 por mando):
//   Joystick X  -> GPIO0 (ADC1_CH0)
//   Joystick Y  -> GPIO1 (ADC1_CH1)
//   Boton (SW)  -> GPIO10, activo en bajo
//   Ataque G3   -> GPIO3 (golpe_out, activo en alto), solo con SIN_FPGA = true
//   UART1 con la FPGA del mando: RX GPIO20, TX GPIO21, 115200 8N1
//
// La ESP32-C3 tiene Wi-Fi y Bluetooth LE, pero NO Bluetooth clasico, por eso
// el enlace es ESP-NOW (sobre Wi-Fi). No hay que emparejar ni escribir MAC.
//
// Montaje normal (SIN_FPGA = false): la FPGA del mando usa la misma linea
// (FPGA -> GPIO20) para dos cosas, y la C3 atiende las dos a la vez:
//   1. Solicitud del G5: cada 10 ms la FPGA envia '?' (0x3F). La C3 lee el
//      joystick y responde por GPIO21 con la trama de 8 bytes (ataque = 0).
//      La FPGA guarda X e Y en 0x42 y 0x43.
//   2. Tramas del empaquetador: la FPGA junta X, Y, boton y golpe (G3) en la
//      misma trama de 8 bytes y la envia ~30 veces/s. La C3 la valida y la
//      reenvia por ESP-NOW a la consola sin cambiarla.
// Un '?' solo cuenta como solicitud si llega fuera de una trama (la FPGA no lo
// envia en medio de una); dentro de una trama 0x3F es un dato mas.
//
// Prueba sin FPGA (SIN_FPGA = true): la C3 lee joystick, boton y ataque, arma
// la trama ella misma y la envia ~30 veces/s por ESP-NOW. Sirve para probar el
// enlace con la consola antes de tener la FPGA del mando.
//
// Trama: [0] 0xAA [1] jugador [2] secuencia [3] X int8 [4] Y int8
//        [5] boton bit0 [6] ataque bit0 [7] XOR de los bytes 1 a 6
//
// Placa en el IDE: "ESP32C3 Dev Module" (o "Nologo ESP32C3 Super Mini"),
// con "USB CDC On Boot: Enabled" para que Serial vaya por el USB.
// No mover la palanca al encender: se mide el centro de los ejes.
// -----------------------------------------------------------------------------
#include <WiFi.h>
#include <esp_now.h>
#include <esp_wifi.h>

// ======================= CONFIGURACION POR MANDO ============================
#define JUGADOR      1       // 1 para el mando del J1, 2 para el del J2
#define SIN_FPGA     false   // true solo para probar el enlace sin la FPGA
#define INVERTIR_X   false
#define INVERTIR_Y   false
#define USAR_CLICK   true    // false: se ignora el click de la palanca (sección 8.5 del README)
#define CANAL_WIFI   1       // el mismo en la consola
// ============================================================================

const int PIN_X      = 34;   // D34, ADC1_CH6 (el ADC2 no sirve con el Wi-Fi encendido)
const int PIN_Y      = 35;   // D35, ADC1_CH7
const int PIN_SW     = 27;   // D27
const int PIN_ATAQUE = 33;   // D33 (en el ESP32 clásico GPIO3 es el RX del USB)
const int PIN_RX1    = 16;   // D16 (RX2), desde la FPGA del mando: Tang 29
const int PIN_TX1    = 17;   // D17 (TX2), hacia la FPGA del mando: Tang 30

const uint8_t  CABECERA    = 0xAA;
const uint8_t  SOLICITUD   = 0x3F;   // '?'
const uint32_t PERIODO_MS  = 33;     // ~30 tramas/s (solo SIN_FPGA)
const uint32_t PLAZO_US    = 3000;   // trama cortada: se descarta tras 3 ms sin bytes
const int      ZONA_MUERTA = 80;
const int      ADC_MIN = 0, ADC_MAX = 4095;

uint8_t DESTINO[6] = {0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF};

HardwareSerial SerialFPGA(2);
int centro_x = 2048, centro_y = 2048;
uint8_t secuencia = 0;
uint8_t ultima[8] = {CABECERA, JUGADOR, 0, 0, 0, 0, 0, JUGADOR};  // ultima trama que salio por radio
uint32_t envios_fallidos = 0, reenviadas = 0, respuestas = 0, descartadas = 0;
uint32_t ultima_solicitud = 0, ultima_trama = 0;

int leerADC(int pin) {
  int s = 0;
  for (int i = 0; i < 4; i++) s += analogRead(pin);
  return s >> 2;
}

int8_t aEje(int crudo, int centro, bool invertir) {
  int d = crudo - centro, v;
  if (d > ZONA_MUERTA)       v = (long)(d - ZONA_MUERTA) * 127 / (ADC_MAX - centro - ZONA_MUERTA);
  else if (d < -ZONA_MUERTA) v = (long)(d + ZONA_MUERTA) * 127 / (centro - ADC_MIN - ZONA_MUERTA);
  else                       v = 0;
  if (v > 127) v = 127;
  if (v < -127) v = -127;
  return (int8_t)(invertir ? -v : v);
}

void calibrarCentro() {
  long sx = 0, sy = 0;
  for (int i = 0; i < 32; i++) { sx += analogRead(PIN_X); sy += analogRead(PIN_Y); delay(2); }
  centro_x = sx / 32; centro_y = sy / 32;
  if (centro_x < 1000 || centro_x > 3000) centro_x = 2048;
  if (centro_y < 1000 || centro_y > 3000) centro_y = 2048;
}

// Lee el joystick y arma la trama. El ataque solo se lee en la prueba sin
// FPGA; con FPGA el golpe del G3 lo pone el empaquetador.
void armarTrama(uint8_t *t) {
  bool boton  = USAR_CLICK && (digitalRead(PIN_SW) == LOW);
  bool ataque = SIN_FPGA && (digitalRead(PIN_ATAQUE) == HIGH);
  int8_t x = aEje(leerADC(PIN_X), centro_x, INVERTIR_X);
  int8_t y = -aEje(leerADC(PIN_Y), centro_y, INVERTIR_Y);   // Y > 0 = arriba
  t[0] = CABECERA; t[1] = JUGADOR; t[2] = secuencia++;
  t[3] = (uint8_t)x; t[4] = (uint8_t)y;
  t[5] = boton ? 1 : 0; t[6] = ataque ? 1 : 0;
  t[7] = t[1] ^ t[2] ^ t[3] ^ t[4] ^ t[5] ^ t[6];
}

bool tramaValida(const uint8_t *t) {
  if (t[0] != CABECERA || (t[1] != 1 && t[1] != 2)) return false;
  return (t[1] ^ t[2] ^ t[3] ^ t[4] ^ t[5] ^ t[6]) == t[7];
}

void enviar(const uint8_t *t) {
  if (esp_now_send(DESTINO, t, 8) != ESP_OK) envios_fallidos++;
}

// Respuesta a '?': la lectura del joystick va solo a la FPGA, no por radio
void responderSolicitud() {
  uint8_t t[8];
  armarTrama(t);
  SerialFPGA.write(t, 8);
  respuestas++;
  ultima_solicitud = millis();
}

// Procesa un byte que llega de la FPGA.
//   Fuera de trama: '?' es solicitud, 0xAA abre una trama, lo demas se ignora.
//   Dentro de trama: se guardan 8 bytes; si la trama es valida se reenvia.
//   Si no es valida, los bytes 1 a 7 se vuelven a pasar por aqui para buscar
//   otra cabecera (o una solicitud) entre ellos. Son 7, asi que no alcanzan a
//   cerrar otra trama y la llamada no se repite.
uint8_t  trama[8];
int      n = 0;             // bytes guardados de la trama en curso (0 = fuera de trama)
uint32_t t_byte = 0;        // micros() del ultimo byte leido

void procesarByte(uint8_t b) {
  if (n == 0) {
    if (b == SOLICITUD)     responderSolicitud();
    else if (b == CABECERA) { trama[0] = b; n = 1; }
    return;
  }
  trama[n++] = b;
  if (n < 8) return;
  n = 0;
  if (tramaValida(trama)) {
    enviar(trama);
    memcpy(ultima, trama, 8);
    reenviadas++;
    ultima_trama = millis();
  } else {
    uint8_t resto[7];
    memcpy(resto, trama + 1, 7);
    descartadas++;
    for (int i = 0; i < 7; i++) procesarByte(resto[i]);
  }
}

void atenderFPGA() {
  if (!SerialFPGA.available()) {
    // El plazo se mide solo con el buffer vacio, para no descartar una trama
    // cuyos bytes ya llegaron mientras el loop estaba ocupado.
    if (n > 0 && micros() - t_byte > PLAZO_US) { n = 0; descartadas++; }
    return;
  }
  while (SerialFPGA.available()) procesarByte((uint8_t)SerialFPGA.read());
  t_byte = micros();
}

void setup() {
  Serial.begin(115200);
  pinMode(PIN_SW, INPUT_PULLUP);
  pinMode(PIN_ATAQUE, INPUT_PULLDOWN);
  analogReadResolution(12);
  analogSetAttenuation(ADC_11db);
  SerialFPGA.begin(115200, SERIAL_8N1, PIN_RX1, PIN_TX1);

  calibrarCentro();   // no tocar el joystick al encender

  WiFi.mode(WIFI_STA);
  WiFi.setTxPower(WIFI_POWER_8_5dBm);   // Cambio del G5: 8,5 dBm alcanzan para una sala
  WiFi.disconnect();
  esp_wifi_set_channel(CANAL_WIFI, WIFI_SECOND_CHAN_NONE);
  if (esp_now_init() != ESP_OK) Serial.println("Error iniciando ESP-NOW");
  esp_now_peer_info_t par = {};
  memcpy(par.peer_addr, DESTINO, 6);
  par.channel = CANAL_WIFI;
  par.encrypt = false;
  esp_now_add_peer(&par);

  Serial.printf("G1 mando ESP32 DevKit J%d listo (%s). MAC=%s\n", JUGADOR,
                SIN_FPGA ? "sin FPGA" : "con FPGA", WiFi.macAddress().c_str());
}

void loop() {
  if (SIN_FPGA) {
    static uint32_t ultimo = 0;
    if (millis() - ultimo >= PERIODO_MS) {
      ultimo = millis();
      armarTrama(ultima);
      enviar(ultima);
    }
  } else {
    atenderFPGA();
  }

  // Estado por el monitor serie cada 500 ms
  static uint32_t dep = 0;
  uint32_t ahora = millis();
  if (ahora - dep > 500) {
    dep = ahora;
    Serial.printf("J%d seq=%3u X=%4d Y=%4d B=%u A=%u | respuestas=%lu reenviadas=%lu descartadas=%lu fallos=%lu\n",
                  ultima[1], ultima[2], (int8_t)ultima[3], (int8_t)ultima[4],
                  ultima[5], ultima[6], (unsigned long)respuestas,
                  (unsigned long)reenviadas, (unsigned long)descartadas,
                  (unsigned long)envios_fallidos);
    if (!SIN_FPGA && ahora - ultima_solicitud > 1000)
      Serial.println("Sin '?' de la FPGA en 1 s: revisar D16 (GPIO16), GND y que la FPGA este cargada");
    if (!SIN_FPGA && ahora - ultima_trama > 1000)
      Serial.println("Sin tramas del empaquetador en 1 s");
  }
}
