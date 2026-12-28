"""Simule l'ESP32 en Wi-Fi pour essayer l'application sans matériel.

    python simulateur_esp32.py

Dans l'application : adresse affichée ci-dessous, clé "test".
Au clavier : un nombre de 0 à 100 = niveau, "main" = main détectée,
"bloque" = panne moteur, "q" = quitter.
"""
import argparse
import json
import socket
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs

DUREE_MOUVEMENT = 2.0  # secondes
OUVERT = 5.0


class Poubelle:
    def __init__(self):
        self.verrou = threading.Lock()
        self.etat, self.erreur = "FERME", "AUCUNE"
        self.auto, self.niveau, self.pleine = True, 42, False
        self.debut = time.monotonic()

    def _passer(self, etat):
        self.etat, self.debut = etat, time.monotonic()

    def _avancer(self):
        duree = time.monotonic() - self.debut
        if self.etat == "OUVERTURE" and duree >= DUREE_MOUVEMENT:
            self._passer("OUVERT")
        elif self.etat == "OUVERT" and self.auto and duree >= OUVERT:
            self._passer("FERMETURE")
        elif self.etat == "FERMETURE" and duree >= DUREE_MOUVEMENT:
            self._passer("FERME")

    def commander(self, cmd):
        with self.verrou:
            self._avancer()
            if cmd == "OPEN":
                self.erreur = "AUCUNE"
                self._passer("OUVERT" if self.etat == "OUVERT" else "OUVERTURE")
            elif cmd == "CLOSE":
                self.erreur = "AUCUNE"
                if self.etat != "FERME":
                    self._passer("FERMETURE")
            elif cmd in ("AUTO", "MANUAL"):
                self.auto = cmd == "AUTO"
                if self.etat == "OUVERT":
                    self.debut = time.monotonic()
            elif cmd == "CAL_EMPTY":
                return self.etat == "FERME"
            else:
                return False
            return True

    def regler_niveau(self, n):
        with self.verrou:
            self.niveau = n
            # Mêmes seuils que config.h : 90 % et 80 %.
            self.pleine = n > 80 if self.pleine else n >= 90

    def bloquer(self):
        with self.verrou:
            self.erreur = "SURINTENSITE"
            self._passer("ERREUR")

    def json(self):
        with self.verrou:
            self._avancer()
            bouge = self.etat in ("OUVERTURE", "FERMETURE")
            return {
                "etat": self.etat, "mode": "AUTO" if self.auto else "MANUAL",
                "niveau": self.niveau, "pleine": self.pleine, "erreur": self.erreur,
                "distance": 300 - self.niveau * 24 // 10, "courant": 400 if bouge else 0,
            }


def creer_serveur(poubelle, cle, port):
    class Requete(BaseHTTPRequestHandler):
        def repondre(self, code, contenu):
            corps = json.dumps(contenu).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(corps)))
            self.end_headers()
            self.wfile.write(corps)

        def autorise(self):
            if self.headers.get("X-Api-Key") == cle:
                return True
            self.repondre(401, {"erreur": "cle invalide"})
            return False

        def do_GET(self):
            if not self.autorise():
                return
            if self.path == "/api/status":
                self.repondre(200, poubelle.json())
            elif self.path == "/api/history":  # remplissage fictif sur 20 h
                self.repondre(200, [{"age": i * 900, "niveau": max(0, 42 - i // 2)} for i in range(80, 0, -1)])
            else:
                self.repondre(404, {})

        def do_POST(self):
            corps = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()
            if not self.autorise():
                return
            cmd = parse_qs(corps).get("cmd", [""])[0]
            ok = self.path == "/api/command" and poubelle.commander(cmd)
            print(f"Commande {cmd} : {'acceptée' if ok else 'refusée'}", flush=True)
            self.repondre(200 if ok else 400, {"ok": ok})

        def log_message(self, *_):
            pass

    return ThreadingHTTPServer(("0.0.0.0", port), Requete)


def adresse_locale():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        try:
            s.connect(("192.0.2.1", 9))  # n'envoie rien : choisit seulement la carte réseau
            return s.getsockname()[0]
        except OSError:
            return "127.0.0.1"


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--port", type=int, default=8090)
    a.add_argument("--cle", default="test")
    o = a.parse_args()
    poubelle = Poubelle()
    serveur = creer_serveur(poubelle, o.cle, o.port)
    threading.Thread(target=serveur.serve_forever, daemon=True).start()
    print(f"Adresse : {adresse_locale()}:{o.port}   Clé : {o.cle}", flush=True)
    while True:
        try:
            s = input("> ").strip().lower()
        except (EOFError, KeyboardInterrupt):
            break
        if s == "q":
            break
        if s.isdigit() and int(s) <= 100:
            poubelle.regler_niveau(int(s))
        elif s == "main":
            if poubelle.json()["mode"] == "AUTO":
                poubelle.commander("OPEN")
        elif s == "bloque":
            poubelle.bloquer()
        elif s:
            print('Entrez 0 à 100, "main", "bloque" ou "q".')
    serveur.shutdown()


if __name__ == "__main__":
    main()
