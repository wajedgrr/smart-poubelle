/*
  SMART TRASH BIN - ESP32 DevKit V1
  Carte : "ESP32 Dev Module" - Partition Scheme : "Huge APP (3MB No OTA/1MB SPIFFS)"
  Bibliothèques : Adafruit SSD1306, Adafruit GFX, Adafruit INA219,
                  VL53L0X (Pololu), NimBLE-Arduino 2.x

  - Tâche moteur (5 ms, prioritaire) : fins de course, courant, moteur.
  - loop() : capteurs, écran, LED, Wi-Fi, Bluetooth.
  Ainsi, un réseau lent ne retarde jamais l'arrêt du moteur.
*/
#include <Adafruit_INA219.h>
#include <Adafruit_SSD1306.h>
#include <ESPmDNS.h>
#include <NimBLEDevice.h>
#include <Preferences.h>
#include <VL53L0X.h>
#include <WebServer.h>
#include <WiFi.h>
#include <Wire.h>

#include <algorithm>
#include <atomic>

#include "config.h"
#include "couvercle.h"
#if __has_include("secrets.h")
#include "secrets.h"
#else
#include "secrets.example.h"
#warning "secrets.h absent : copiez secrets.example.h et mettez vos identifiants"
#endif

#define BLE_SERVICE_UUID "7a1e0001-5b1c-4c0e-9d3a-2f6b8c4d1e00"
#define BLE_ETAT_UUID    "7a1e0002-5b1c-4c0e-9d3a-2f6b8c4d1e00"
#define BLE_ORDRE_UUID   "7a1e0003-5b1c-4c0e-9d3a-2f6b8c4d1e00"

Adafruit_SSD1306 ecran(128, 64, &Wire, -1);
Adafruit_INA219 ina219(0x40);
VL53L0X laser;
WebServer serveur(80);
Preferences memoire;
NimBLECharacteristic* bleEtat = nullptr;
bool ecranOk = false, laserOk = false, inaOk = false;

// ---------- Données partagées avec la tâche moteur ----------
std::atomic<Etat> etat{Etat::INCONNU};
std::atomic<Erreur> erreur{Erreur::AUCUNE};
std::atomic<Ordre> ordreMoteur{Ordre::AUCUN};
std::atomic<bool> modeAuto{true}, mainPresente{false};
std::atomic<int> courantMa{0};

// ---------- Données de loop() ----------
enum class Cmd : uint8_t { INVALIDE, OPEN, CLOSE, AUTO, MANUAL, CAL_EMPTY };
QueueHandle_t fileCommandes;  // commandes Bluetooth, exécutées dans loop()
int niveau = -1;              // en %, -1 = inconnu
int distanceMm = -1;
uint16_t distanceVide = DISTANCE_VIDE_MM;
bool pleine = false;
struct Point { uint32_t t; int8_t niveau; };
Point historique[HISTORIQUE_TAILLE];
int histoDebut = 0, histoNb = 0;
int bipsRestants = 0;

const char* texte(Etat e) {
  switch (e) {
    case Etat::FERME: return "FERME";
    case Etat::OUVERTURE: return "OUVERTURE";
    case Etat::OUVERT: return "OUVERT";
    case Etat::FERMETURE: return "FERMETURE";
    case Etat::ERREUR: return "ERREUR";
    default: return "INCONNU";
  }
}

const char* texte(Erreur e) {
  switch (e) {
    case Erreur::FINS_DE_COURSE: return "FINS_DE_COURSE";
    case Erreur::DELAI: return "DELAI";
    case Erreur::SURINTENSITE: return "SURINTENSITE";
    case Erreur::CAPTEUR_COURANT: return "CAPTEUR_COURANT";
    default: return "AUCUNE";
  }
}

// ==================== MOTEUR ====================
// frein : EN actif et PWM à 0, le BTS7960 met le moteur en court-circuit.
void piloterMoteur(int pwm, bool frein = false) {
  ledcWrite(PIN_MOT_OUVRE, pwm > 0 ? pwm : 0);
  ledcWrite(PIN_MOT_FERME, pwm < 0 ? -pwm : 0);
  digitalWrite(PIN_MOT_EN, pwm != 0 || frein ? HIGH : LOW);
}

void tacheMoteur(void*) {
  Couvercle couvercle;
  float mA = 0;
  bool courantOk = inaOk;
  uint32_t tCourant = 0;
  TickType_t reveil = xTaskGetTickCount();
  for (;;) {
    const uint32_t t = millis();
    if (inaOk && t - tCourant >= 20) {
      tCourant = t;
      mA = fabsf(ina219.getCurrent_mA());
      courantOk = ina219.success();
      courantMa = (int)mA;
    }
    Entrees e;
    e.t = t;
    // Contact NC : fermé = LOW ; position atteinte ou fil coupé = HIGH.
    e.finOuvert = digitalRead(PIN_FIN_OUVERT) == HIGH;
    e.finFerme = digitalRead(PIN_FIN_FERME) == HIGH;
    e.courantOk = courantOk;
    e.courantMa = mA;
    e.main = mainPresente;
    e.modeAuto = modeAuto;
    e.ordre = ordreMoteur.exchange(Ordre::AUCUN);
    const int pwm = couvercle.actualiser(e);
    piloterMoteur(pwm, FREIN_OUVERT && couvercle.etat() == Etat::OUVERT);
    etat = couvercle.etat();
    erreur = couvercle.erreur();
    vTaskDelayUntil(&reveil, pdMS_TO_TICKS(5));
  }
}

// ==================== CAPTEURS ====================
void lireMain() {
  static uint32_t tDernier = 0;
  static int suite = 0;
  if (millis() - tDernier < MAIN_PERIODE_MS) return;
  tDernier = millis();
  digitalWrite(PIN_MAIN_TRIG, HIGH);
  delayMicroseconds(10);
  digitalWrite(PIN_MAIN_TRIG, LOW);
  const uint32_t us = pulseIn(PIN_MAIN_ECHO, HIGH, 6000);  // environ 1 m maximum
  const float cm = us / 58.0f;
  const bool proche = us > 0 && cm <= MAIN_DISTANCE_CM;
  suite = proche ? std::min(suite + 1, 2) : 0;
  mainPresente = suite >= 2;  // deux mesures de suite : évite les fausses détections
}

int lireDistance() {  // médiane de 5 mesures, -1 si échec
  int v[5], n = 0;
  for (int i = 0; i < 5; i++) {
    const int d = laser.readRangeSingleMillimeters();
    if (!laser.timeoutOccurred() && d > 0 && d < 2000) v[n++] = d;
  }
  if (n < 3) return -1;
  std::sort(v, v + n);
  return v[n / 2];
}

void lireNiveau() {
  static uint32_t tDernier = 0, tFerme = 0;
  static int suite = 0;
  const uint32_t t = millis();
  if (etat != Etat::FERME) {  // le capteur est sous le couvercle
    tFerme = t;
    return;
  }
  if (!laserOk || t - tFerme < 2000 || t - tDernier < NIVEAU_PERIODE_MS) return;
  tDernier = t;
  distanceMm = lireDistance();
  if (distanceMm < 0) {
    niveau = -1;
    return;
  }
  // Bien plus loin que le fond : couvercle levé à la main, mesure ignorée.
  if (distanceMm > distanceVide + 60) return;
  niveau = constrain((distanceVide - distanceMm) * 100 / (distanceVide - DISTANCE_PLEIN_MM), 0, 100);

  // Trois mesures de suite avant de changer l'alerte.
  const bool change = pleine ? niveau <= SEUIL_FIN_PLEIN : niveau >= SEUIL_PLEIN;
  suite = change ? suite + 1 : 0;
  if (suite >= 3) {
    pleine = !pleine;
    suite = 0;
    if (pleine) bipsRestants = 3;
  }
}

void enregistrerHistorique() {
  static uint32_t tDernier = 0;
  if (niveau < 0 || (histoNb > 0 && millis() - tDernier < HISTORIQUE_PERIODE_MS)) return;
  tDernier = millis();
  historique[(histoDebut + histoNb) % HISTORIQUE_TAILLE] = {tDernier, (int8_t)niveau};
  if (histoNb < HISTORIQUE_TAILLE) histoNb++;
  else histoDebut = (histoDebut + 1) % HISTORIQUE_TAILLE;
}

// ==================== COMMANDES ====================
Cmd lireCommande(const char* s) {
  if (!strcmp(s, "OPEN")) return Cmd::OPEN;
  if (!strcmp(s, "CLOSE")) return Cmd::CLOSE;
  if (!strcmp(s, "AUTO")) return Cmd::AUTO;
  if (!strcmp(s, "MANUAL")) return Cmd::MANUAL;
  if (!strcmp(s, "CAL_EMPTY")) return Cmd::CAL_EMPTY;
  return Cmd::INVALIDE;
}

bool executer(Cmd c) {
  switch (c) {
    case Cmd::OPEN: ordreMoteur = Ordre::OUVRIR; return true;
    case Cmd::CLOSE: ordreMoteur = Ordre::FERMER; return true;
    case Cmd::AUTO:
    case Cmd::MANUAL:
      modeAuto = c == Cmd::AUTO;
      memoire.putBool("auto", modeAuto);
      return true;
    case Cmd::CAL_EMPTY: {  // poubelle vide, couvercle fermé
      if (!laserOk || etat != Etat::FERME) return false;
      const int d = lireDistance();
      if (d < DISTANCE_PLEIN_MM + 50) return false;
      distanceVide = d;
      memoire.putUShort("vide", distanceVide);
      return true;
    }
    default: return false;
  }
}

void ecrireEtat(char* buf, size_t taille) {
  snprintf(buf, taille,
           "{\"etat\":\"%s\",\"mode\":\"%s\",\"niveau\":%d,\"pleine\":%s,"
           "\"erreur\":\"%s\",\"distance\":%d,\"courant\":%d}",
           texte(etat.load()), modeAuto ? "AUTO" : "MANUAL", niveau, pleine ? "true" : "false",
           texte(erreur.load()), distanceMm, courantMa.load());
}

// ==================== WI-FI ====================
bool cleValide() {
  if (serveur.header("X-Api-Key") == API_KEY) return true;
  serveur.send(401, "application/json", "{\"erreur\":\"cle invalide\"}");
  return false;
}

void demarrerWifi() {
  if (strlen(WIFI_SSID) == 0) return;
  WiFi.mode(WIFI_STA);
  WiFi.setHostname("smartbin");
  WiFi.setAutoReconnect(true);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);

  static const char* entetes[] = {"X-Api-Key"};
  serveur.collectHeaders(entetes, 1);
  serveur.on("/api/status", HTTP_GET, [] {
    if (!cleValide()) return;
    char json[220];
    ecrireEtat(json, sizeof json);
    serveur.send(200, "application/json", json);
  });
  serveur.on("/api/history", HTTP_GET, [] {  // "age" = secondes écoulées
    if (!cleValide()) return;
    String json = "[";
    for (int i = 0; i < histoNb; i++) {
      const Point& p = historique[(histoDebut + i) % HISTORIQUE_TAILLE];
      if (i) json += ',';
      json += "{\"age\":" + String((millis() - p.t) / 1000) + ",\"niveau\":" + String(p.niveau) + "}";
    }
    serveur.send(200, "application/json", json + "]");
  });
  serveur.on("/api/command", HTTP_POST, [] {  // champ : cmd=OPEN
    if (!cleValide()) return;
    const bool ok = executer(lireCommande(serveur.arg("cmd").c_str()));
    serveur.send(ok ? 200 : 400, "application/json", ok ? "{\"ok\":true}" : "{\"ok\":false}");
  });
}

void gererWifi() {
  static bool lance = false;
  if (WiFi.status() == WL_CONNECTED && !lance) {
    lance = true;
    serveur.begin();
    if (MDNS.begin("smartbin")) MDNS.addService("http", "tcp", 80);
    Serial.printf("Wi-Fi : http://%s\n", WiFi.localIP().toString().c_str());
  }
  if (lance) serveur.handleClient();
}

// ==================== BLUETOOTH LE ====================
class RecevoirOrdre : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c, NimBLEConnInfo&) override {
    const Cmd cmd = lireCommande(c->getValue().c_str());
    if (cmd != Cmd::INVALIDE) xQueueSend(fileCommandes, &cmd, 0);
  }
};

void demarrerBluetooth() {
  NimBLEDevice::init("SmartBin");
  NimBLEDevice::setMTU(247);
  // Appairage avec code : un voisin ne peut pas ouvrir la poubelle.
  NimBLEDevice::setSecurityAuth(true, true, true);
  NimBLEDevice::setSecurityIOCap(BLE_HS_IO_DISPLAY_ONLY);
  NimBLEDevice::setSecurityPasskey(BLE_PASSKEY);
  NimBLEServer* s = NimBLEDevice::createServer();
  s->advertiseOnDisconnect(true);
  NimBLEService* service = s->createService(BLE_SERVICE_UUID);
  bleEtat = service->createCharacteristic(
      BLE_ETAT_UUID, NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::READ_ENC |
                         NIMBLE_PROPERTY::READ_AUTHEN | NIMBLE_PROPERTY::NOTIFY);
  service->createCharacteristic(BLE_ORDRE_UUID, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_ENC |
                                                    NIMBLE_PROPERTY::WRITE_AUTHEN)
      ->setCallbacks(new RecevoirOrdre());
  s->start();
  NimBLEAdvertising* pub = NimBLEDevice::getAdvertising();
  pub->addServiceUUID(BLE_SERVICE_UUID);
  pub->enableScanResponse(true);
  pub->setName("SmartBin");
  pub->start();
}

void publierBluetooth() {
  static uint32_t tDernier = 0;
  static char ancien[220] = "";
  if (millis() - tDernier < 500) return;
  tDernier = millis();
  char json[220];
  ecrireEtat(json, sizeof json);
  if (!strcmp(json, ancien)) return;
  strcpy(ancien, json);
  bleEtat->setValue(std::string(json));
  bleEtat->notify();
}

// ==================== AFFICHAGE ====================
void afficher() {
  static uint32_t tDernier = 0;
  if (!ecranOk || millis() - tDernier < 500) return;
  tDernier = millis();
  ecran.clearDisplay();
  ecran.setTextSize(1);
  ecran.setCursor(0, 0);
  ecran.printf("SMART BIN    %s", modeAuto ? "AUTO" : "MANUEL");
  ecran.setTextSize(3);
  ecran.setCursor(0, 14);
  if (niveau >= 0) ecran.printf("%d%%", niveau);
  else ecran.print("--%");
  ecran.setTextSize(1);
  if (pleine) {
    ecran.setCursor(86, 20);
    ecran.print("PLEINE");
  }
  ecran.setCursor(0, 42);
  ecran.print(etat == Etat::ERREUR ? texte(erreur.load()) : texte(etat.load()));
  ecran.setCursor(0, 55);
  if (WiFi.status() == WL_CONNECTED) ecran.print(WiFi.localIP());
  else ecran.print("Wi-Fi non connecte");
  ecran.display();
}

void signaler() {  // LED : rouge fixe = pleine, rouge clignotante = erreur
  const bool enErreur = etat == Etat::ERREUR;
  const bool clignote = (millis() / 300) % 2;
  digitalWrite(PIN_LED_ROUGE, enErreur ? clignote : pleine);
  digitalWrite(PIN_LED_VERTE, !enErreur && !pleine);

  static bool etaitErreur = false;
  if (enErreur && !etaitErreur) bipsRestants = 2;
  etaitErreur = enErreur;

  static uint32_t tBip = 0;
  static bool sonne = false;
  if ((sonne || bipsRestants > 0) && millis() - tBip >= 150) {
    tBip = millis();
    sonne = !sonne;
    if (!sonne) bipsRestants--;
    digitalWrite(PIN_BUZZER, sonne);
  }
}

// ==================== DEMARRAGE ====================
void setup() {
  // Le moteur est mis à l'arrêt avant toute autre chose.
  pinMode(PIN_MOT_EN, OUTPUT);
  digitalWrite(PIN_MOT_EN, LOW);
  ledcAttach(PIN_MOT_OUVRE, 20000, 8);
  ledcAttach(PIN_MOT_FERME, 20000, 8);
  piloterMoteur(0);

  Serial.begin(115200);
  pinMode(PIN_FIN_OUVERT, INPUT_PULLUP);
  pinMode(PIN_FIN_FERME, INPUT_PULLUP);
  pinMode(PIN_MAIN_TRIG, OUTPUT);
  pinMode(PIN_MAIN_ECHO, INPUT);
  pinMode(PIN_LED_ROUGE, OUTPUT);
  pinMode(PIN_LED_VERTE, OUTPUT);
  pinMode(PIN_BUZZER, OUTPUT);

  Wire.begin(PIN_SDA, PIN_SCL);
  ecranOk = ecran.begin(SSD1306_SWITCHCAPVCC, 0x3C);
  if (ecranOk) ecran.setTextColor(SSD1306_WHITE);
  inaOk = ina219.begin(&Wire);
  laser.setTimeout(100);
  laserOk = laser.init();
  Wire.setClock(400000);
  Serial.printf("OLED:%d INA219:%d VL53L0X:%d\n", ecranOk, inaOk, laserOk);
  if (!strcmp(API_KEY, "changez-moi")) Serial.println("ATTENTION : changez API_KEY dans secrets.h");

  memoire.begin("smartbin", false);
  modeAuto = memoire.getBool("auto", true);
  distanceVide = memoire.getUShort("vide", DISTANCE_VIDE_MM);
  fileCommandes = xQueueCreate(8, sizeof(Cmd));

  xTaskCreatePinnedToCore(tacheMoteur, "moteur", 4096, nullptr, 5, nullptr, 1);
  demarrerWifi();
  demarrerBluetooth();
}

void loop() {
  Cmd c;
  while (xQueueReceive(fileCommandes, &c, 0) == pdTRUE) executer(c);
  lireMain();
  lireNiveau();
  enregistrerHistorique();
  gererWifi();
  publierBluetooth();
  afficher();
  signaler();
  delay(2);
}
