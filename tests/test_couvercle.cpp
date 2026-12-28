// Test sur PC : g++ -std=c++17 test_couvercle.cpp -o test && ./test
#include <cstdio>
#include "../esp32_smart_bin/couvercle.h"

struct Banc {  // simulation simple du bras : 0 = fermé, 1 = ouvert
  Couvercle c;
  uint32_t t;
  double pos;
  bool autoM = true, main = false, ina = true, filOuvert = false, bloque = false;
  int pwm = 0;
  Banc(double p, uint32_t t0 = 1000) : t(t0), pos(p) {}
  void pas(Ordre o = Ordre::AUCUN) {
    Entrees e{t, pos >= 1 || filOuvert, pos <= 0, ina, bloque && pwm ? 2500.f : 400.f, main, autoM, o};
    pwm = c.actualiser(e);
    if (!bloque) pos += pwm / 180.0 * 0.005 / 2.0;
    t += 5;
  }
  void ms(uint32_t d) { for (uint32_t i = 0; i < d; i += 5) pas(); }
};

int echecs = 0;
void verifier(bool ok, const char* nom) {
  printf("%s %s\n", ok ? "OK   " : "ECHEC", nom);
  if (!ok) echecs++;
}

int main() {
  { Banc b(0.5); b.ms(6000); verifier(b.c.etat() == Etat::FERME && b.pwm == 0, "demarrage a mi-course : retour en bas"); }
  { Banc b(0); b.pas(); b.main = true; b.ms(3000); verifier(b.c.etat() == Etat::OUVERT && b.pwm == 0, "main : ouverture");
    b.ms(10000); verifier(b.c.etat() == Etat::OUVERT, "main presente : reste ouvert");
    b.main = false; b.ms(4900); verifier(b.c.etat() == Etat::OUVERT, "encore ouvert avant 5 s");
    b.ms(200); verifier(b.c.etat() == Etat::FERMETURE, "fermeture apres 5 s");
    b.ms(1000); b.main = true; b.ms(50); verifier(b.c.etat() == Etat::OUVERTURE && b.pwm == 0, "main pendant la fermeture : reouverture avec pause"); }
  { Banc b(0); b.autoM = false; b.pas(); b.main = true; b.ms(3000); verifier(b.c.etat() == Etat::FERME, "manuel : main ignoree");
    b.pas(Ordre::OUVRIR); b.ms(20000); verifier(b.c.etat() == Etat::OUVERT, "manuel : OPEN reste ouvert");
    b.pas(Ordre::FERMER); b.ms(6000); verifier(b.c.etat() == Etat::FERME, "manuel : CLOSE"); }
  { Banc b(0); b.pas(); b.bloque = true; b.pas(Ordre::OUVRIR); b.ms(900);
    verifier(b.c.erreur() == Erreur::SURINTENSITE && b.pwm == 0, "blocage : coupure par surintensite");
    b.main = true; b.ms(2000); verifier(b.c.etat() == Etat::ERREUR, "erreur : la main ne relance pas");
    b.bloque = false; b.pas(Ordre::OUVRIR); b.ms(3000); verifier(b.c.etat() == Etat::OUVERT, "erreur : OPEN relance"); }
  { Banc b(0); b.pas(); b.pos = -100; b.pas(Ordre::OUVRIR); b.ms(8500); verifier(b.c.erreur() == Erreur::DELAI && b.pwm == 0, "delai depasse"); }
  { Banc b(0); b.filOuvert = true; b.ms(50); verifier(b.c.erreur() == Erreur::FINS_DE_COURSE, "fil de fin de course coupe"); }
  { Banc b(0); b.pas(); b.ina = false; b.pas(Ordre::OUVRIR); b.ms(50); verifier(b.c.erreur() == Erreur::CAPTEUR_COURANT, "INA219 absent : moteur bloque"); }
  { Banc b(0, 0xFFFFFFFFu - 3000); b.pas(); b.main = true; b.ms(2600); b.main = false; b.ms(3000);
    verifier(b.c.etat() == Etat::OUVERT, "passage a zero de millis()"); b.ms(8000); verifier(b.c.etat() == Etat::FERME, "fermeture apres passage a zero"); }
  printf("%d echec(s)\n", echecs);
  return echecs != 0;
}
