# Smart Trash Bin – ESP32

- `esp32_smart_bin/` : programme Arduino. Tous les réglages sont dans `config.h`.
- `documentation/cablage.html` : schémas de câblage et d'alimentation.
- `documentation/dossier.html` : mécanisme, composants et prix, montage, validation.
- `application_flutter/` : application Android.
- `tests/` : test de la logique du couvercle et simulateur d'ESP32 pour PC.

## Installation (Arduino IDE)

1. Bibliothèques à installer : **Adafruit SSD1306**, **Adafruit INA219**, **VL53L0X** (Pololu), **NimBLE-Arduino**. Acceptez les dépendances proposées.
2. Copiez `secrets.example.h` sous le nom `secrets.h`, puis mettez votre Wi-Fi, une clé API et un code Bluetooth à 6 chiffres.
3. Carte : **ESP32 Dev Module**. Partition Scheme : **Huge APP (3MB No OTA/1MB SPIFFS)**.
4. Téléversez, puis ouvrez le moniteur série à 115200 bauds.

## Première mise en route

Faites ces essais **moteur détaché du bras**.

1. Au démarrage, le moniteur doit afficher `OLED:1 INA219:1 VL53L0X:1`.
2. Le moteur part dans le sens « fermeture ». Appuyez à la main sur le fin de course FERMÉ : il doit s'arrêter.
3. Approchez la main du HC-SR04 : le moteur part dans l'autre sens. Appuyez sur le fin de course OUVERT : il doit s'arrêter. Si les sens sont inversés, permutez M+ et M−.
4. Débranchez le fil d'un fin de course et appuyez sur l'autre : l'écran doit afficher `FINS_DE_COURSE`.
5. Montez le bras, relevez le courant normal en mouvement, puis réglez `COURANT_MAX_MA` à environ 1,5 fois cette valeur.
6. Poubelle vide et couvercle fermé, envoyez `CAL_EMPTY` pour enregistrer la distance du fond.

## API Wi-Fi

Chaque requête doit contenir l'en-tête `X-Api-Key`. Le trafic HTTP n'est pas chiffré : à utiliser seulement sur votre réseau local.

| Requête | Effet |
|---|---|
| `GET /api/status` | État, mode, niveau, erreur |
| `GET /api/history` | Niveaux des dernières 24 h (perdus à la coupure de courant) |
| `POST /api/command` avec `cmd=...` | `OPEN`, `CLOSE`, `AUTO`, `MANUAL`, `CAL_EMPTY` |

## Bluetooth LE

Nom : `SmartBin`. Service : `7a1e0001-5b1c-4c0e-9d3a-2f6b8c4d1e00`.

| Caractéristique | Usage |
|---|---|
| `7a1e0002-…` | Lecture et notification du même état JSON que le Wi-Fi |
| `7a1e0003-…` | Écriture d'une commande, par exemple `OPEN` |

Le téléphone demande le code d'appairage à la première utilisation.

## Application Android

Compilation, depuis `application_flutter/` :

```
flutter build apk --release --target-platform android-arm64
```

L'APK se trouve ensuite dans `build/app/outputs/flutter-apk/app-release.apk`.

1. Installez l'APK et acceptez les notifications.
2. **Wi-Fi :** dans Réglages, entrez l'adresse IP affichée sur l'OLED et la valeur `API_KEY`. Réservez cette IP dans votre box pour qu'elle ne change pas.
3. **Bluetooth :** choisissez Bluetooth, puis entrez le code `BLE_PASSKEY` demandé par Android.
4. Poubelle vide et couvercle fermé : **Réglages > Calibrer à vide**.

Notifications : immédiates quand l'application est ouverte. Quand elle est fermée, Android vérifie le niveau environ toutes les 15 minutes, uniquement par Wi-Fi et sur le même réseau. Sur Samsung, réglez la batterie de l'application sur « Non restreinte » pour éviter les retards.

Tests : `flutter test`.

## Essayer l'application sans matériel

Le PC joue le rôle de l'ESP32, en Wi-Fi seulement :

```
python tests/simulateur_esp32.py
```

Dans l'application, entrez l'adresse affichée (avec `:8090`) et la clé `test`. Le téléphone doit être sur le même Wi-Fi que le PC. Si Windows demande une autorisation, acceptez pour les réseaux privés seulement.

Au clavier : un nombre de 0 à 100 change le niveau, `main` simule une main, `bloque` simule une panne, `q` quitte.
