// Logique du couvercle, sans dépendance Arduino : testable sur PC (dossier tests).
// Le bras pousse le couvercle pour l'ouvrir ; il redescend et la gravité le ferme.
#pragma once
#include "config.h"

enum class Etat { INCONNU, FERME, OUVERTURE, OUVERT, FERMETURE, ERREUR };
enum class Erreur { AUCUNE, FINS_DE_COURSE, DELAI, SURINTENSITE, CAPTEUR_COURANT };
enum class Ordre { AUCUN, OUVRIR, FERMER };

struct Entrees {
  uint32_t t;        // millis()
  bool finOuvert;    // true = position atteinte (ou fil coupé)
  bool finFerme;
  bool courantOk;    // l'INA219 répond
  float courantMa;
  bool main;         // main détectée
  bool modeAuto;
  Ordre ordre;       // demande de l'application
};

class Couvercle {
 public:
  Etat etat() const { return etat_; }
  Erreur erreur() const { return erreur_; }

  // A appeler toutes les 5 ms. Retourne le PWM signé : + ouvre, - ferme, 0 arrêt.
  int actualiser(const Entrees& e) {
    // Les deux positions en même temps : impossible, donc fil coupé.
    if (e.finOuvert && e.finFerme) return erreur(Erreur::FINS_DE_COURSE);

    const bool ouvrir = e.ordre == Ordre::OUVRIR || (e.modeAuto && e.main);
    const bool fermer = e.ordre == Ordre::FERMER;

    switch (etat_) {
      case Etat::INCONNU:  // mise sous tension : on ramène le bras en bas
        if (e.finFerme) etat_ = Etat::FERME;
        else demarrer(Etat::FERMETURE, e.t);
        return 0;

      case Etat::FERME:
        if (ouvrir) demarrer(Etat::OUVERTURE, e.t);
        return 0;

      case Etat::OUVERT:
        // Le décompte repart tant que la main est là ou en mode manuel.
        if (e.main || !e.modeAuto || e.ordre == Ordre::OUVRIR) tOuvert_ = e.t;
        if (fermer || (e.modeAuto && e.t - tOuvert_ >= OUVERT_MS))
          demarrer(Etat::FERMETURE, e.t);
        return 0;

      case Etat::OUVERTURE:
        if (e.finOuvert) {
          etat_ = Etat::OUVERT;
          tOuvert_ = e.t;
          return 0;
        }
        if (fermer) {
          demarrer(Etat::FERMETURE, e.t);
          return 0;
        }
        return mouvement(e, PWM_OUVERTURE);

      case Etat::FERMETURE:
        if (e.finFerme) {
          etat_ = Etat::FERME;
          return 0;
        }
        if (ouvrir) {
          demarrer(Etat::OUVERTURE, e.t);
          return 0;
        }
        return mouvement(e, -PWM_FERMETURE);

      case Etat::ERREUR:  // seule une demande volontaire relance le moteur
        if (e.ordre == Ordre::OUVRIR) demarrer(Etat::OUVERTURE, e.t);
        else if (fermer) demarrer(Etat::FERMETURE, e.t);
        return 0;
    }
    return 0;
  }

 private:
  Etat etat_ = Etat::INCONNU;
  Erreur erreur_ = Erreur::AUCUNE;
  uint32_t tDebut_ = 0, tOuvert_ = 0, tCourantOk_ = 0;

  void demarrer(Etat sens, uint32_t t) {
    etat_ = sens;
    erreur_ = Erreur::AUCUNE;
    tDebut_ = tCourantOk_ = t;
  }

  int erreur(Erreur cause) {
    etat_ = Etat::ERREUR;
    erreur_ = cause;
    return 0;
  }

  int mouvement(const Entrees& e, int pwmCible) {
    if (!e.courantOk) return erreur(Erreur::CAPTEUR_COURANT);

    const uint32_t duree = e.t - tDebut_;
    if (duree < PAUSE_INVERSION_MS) return 0;
    if (duree > DELAI_MOUVEMENT_MS) return erreur(Erreur::DELAI);

    if (duree < PAUSE_INVERSION_MS + APPEL_COURANT_MS || e.courantMa < COURANT_MAX_MA)
      tCourantOk_ = e.t;
    else if (e.t - tCourantOk_ >= SURINTENSITE_MS)
      return erreur(Erreur::SURINTENSITE);

    const uint32_t rampe = duree - PAUSE_INVERSION_MS;
    return rampe >= RAMPE_MS ? pwmCible : pwmCible * (int)rampe / (int)RAMPE_MS;
  }
};
