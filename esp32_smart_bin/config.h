// Tous les réglages du Smart Trash Bin sont dans ce fichier.
#pragma once
#include <stdint.h>

// ---------- Broches (ESP32 DevKit V1) ----------
constexpr uint8_t PIN_SDA = 21;         // OLED + VL53L0X + INA219
constexpr uint8_t PIN_SCL = 22;
constexpr uint8_t PIN_MAIN_TRIG = 18;   // HC-SR04
constexpr uint8_t PIN_MAIN_ECHO = 19;   // via pont diviseur 1k / 2k OBLIGATOIRE
constexpr uint8_t PIN_MOT_OUVRE = 25;   // BTS7960 RPWM
constexpr uint8_t PIN_MOT_FERME = 26;   // BTS7960 LPWM
constexpr uint8_t PIN_MOT_EN = 27;      // BTS7960 R_EN + L_EN (10k vers GND)
constexpr uint8_t PIN_FIN_OUVERT = 32;  // contact NC vers GND
constexpr uint8_t PIN_FIN_FERME = 33;   // contact NC vers GND
constexpr uint8_t PIN_LED_ROUGE = 16;
constexpr uint8_t PIN_LED_VERTE = 17;
constexpr uint8_t PIN_BUZZER = 23;      // buzzer actif, via transistor NPN

// ---------- Mouvement : A REGLER sur la vraie poubelle ----------
constexpr int PWM_OUVERTURE = 180;              // 0 à 255
constexpr int PWM_FERMETURE = 110;              // plus lent : descente douce
constexpr bool FREIN_OUVERT = true;               // freine le moteur couvercle ouvert (utile sans vis sans fin)
constexpr uint32_t RAMPE_MS = 400;              // démarrage progressif
constexpr uint32_t PAUSE_INVERSION_MS = 200;    // arrêt avant tout mouvement
constexpr uint32_t DELAI_MOUVEMENT_MS = 8000;   // au-delà : erreur DELAI
constexpr float COURANT_MAX_MA = 1200;          // 1,5 x le courant normal mesuré
constexpr uint32_t APPEL_COURANT_MS = 500;      // pic de démarrage ignoré
constexpr uint32_t SURINTENSITE_MS = 100;       // durée avant coupure
constexpr uint32_t OUVERT_MS = 5000;            // fermeture auto après 5 s

// ---------- Détection de la main ----------
constexpr float MAIN_DISTANCE_CM = 15;
constexpr uint32_t MAIN_PERIODE_MS = 70;

// ---------- Niveau : A REGLER ----------
constexpr uint16_t DISTANCE_VIDE_MM = 300;      // remplacée par la commande CAL_EMPTY
constexpr uint16_t DISTANCE_PLEIN_MM = 60;      // distance capteur-déchets à 100 %
constexpr int SEUIL_PLEIN = 90;                 // % : alerte "pleine"
constexpr int SEUIL_FIN_PLEIN = 80;             // % : fin de l'alerte
constexpr uint32_t NIVEAU_PERIODE_MS = 5000;
constexpr uint32_t HISTORIQUE_PERIODE_MS = 15UL * 60 * 1000;
constexpr int HISTORIQUE_TAILLE = 96;           // 96 x 15 min = 24 h
