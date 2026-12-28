import 'dart:convert';

/// État envoyé par l'ESP32, identique en Wi-Fi et en Bluetooth.
class EtatPoubelle {
  const EtatPoubelle({
    required this.etat,
    required this.modeAuto,
    required this.niveau,
    required this.pleine,
    required this.erreur,
  });

  factory EtatPoubelle.fromJson(String texte) {
    final j = jsonDecode(texte) as Map<String, dynamic>;
    final niveau = j['niveau'] as int;
    return EtatPoubelle(
      etat: j['etat'] as String,
      modeAuto: j['mode'] == 'AUTO',
      niveau: niveau < 0 ? null : niveau,
      pleine: j['pleine'] as bool,
      erreur: j['erreur'] as String,
    );
  }

  final String etat;
  final bool modeAuto;

  /// En pourcentage ; null si la mesure est indisponible.
  final int? niveau;
  final bool pleine;
  final String erreur;

  bool get enErreur => etat == 'ERREUR';

  String get libelle => switch (etat) {
    'FERME' => 'Fermé',
    'OUVERTURE' => 'Ouverture…',
    'OUVERT' => 'Ouvert',
    'FERMETURE' => 'Fermeture…',
    'ERREUR' => 'Arrêt de sécurité',
    _ => 'Initialisation…',
  };

  String get explicationErreur => switch (erreur) {
    'FINS_DE_COURSE' => 'Vérifiez les fils des fins de course.',
    'DELAI' => 'Le mouvement est trop long. Vérifiez le bras et le moteur.',
    'SURINTENSITE' => 'Le couvercle est bloqué. Dégagez-le, puis appuyez sur OPEN ou CLOSE.',
    'CAPTEUR_COURANT' => 'Le capteur de courant INA219 ne répond pas.',
    _ => 'Erreur inconnue.',
  };
}

/// Un point de l'historique du niveau.
class Mesure {
  const Mesure(this.date, this.niveau);
  final DateTime date;
  final int niveau;
}

/// Réunit deux historiques sur 24 h, avec un point toutes les 5 min au plus.
List<Mesure> fusionner(List<Mesure> a, List<Mesure> b, DateTime maintenant) {
  final debut = maintenant.subtract(const Duration(hours: 24));
  final tout = [...a, ...b].where((m) => m.date.isAfter(debut)).toList()
    ..sort((x, y) => x.date.compareTo(y.date));
  final resultat = <Mesure>[];
  for (final m in tout) {
    if (resultat.isEmpty || m.date.difference(resultat.last.date) >= const Duration(minutes: 5)) {
      resultat.add(m);
    }
  }
  return resultat;
}
