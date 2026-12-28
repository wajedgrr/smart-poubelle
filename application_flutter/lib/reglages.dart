import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'etat.dart';

/// Données gardées sur le téléphone.
class Reglages {
  Reglages(this._prefs);
  final SharedPreferences _prefs;

  static Future<Reglages> charger() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // la tâche de fond a pu modifier les valeurs
    return Reglages(prefs);
  }

  bool get bluetooth => _prefs.getBool('bluetooth') ?? false;
  String get adresse => _prefs.getString('adresse') ?? '';
  String get cle => _prefs.getString('cle') ?? '';

  /// Vrai si l'alerte « pleine » a déjà été envoyée.
  bool get dejaAlerte => _prefs.getBool('dejaAlerte') ?? false;
  Future<void> setDejaAlerte(bool v) => _prefs.setBool('dejaAlerte', v);

  Future<void> setBluetooth(bool v) => _prefs.setBool('bluetooth', v);

  Future<void> setWifi(String adresse, String cle) async {
    await _prefs.setString('adresse', nettoyerAdresse(adresse));
    await _prefs.setString('cle', cle.trim());
  }

  static String nettoyerAdresse(String saisie) =>
      saisie.trim().replaceFirst(RegExp('^https?://'), '').split('/').first;

  List<Mesure> get historique => [
    for (final p in jsonDecode(_prefs.getString('historique') ?? '[]') as List)
      Mesure(DateTime.fromMillisecondsSinceEpoch(p[0] as int), p[1] as int),
  ];
  Future<void> setHistorique(List<Mesure> h) => _prefs.setString(
    'historique',
    jsonEncode([
      for (final m in h) [m.date.millisecondsSinceEpoch, m.niveau],
    ]),
  );
}
