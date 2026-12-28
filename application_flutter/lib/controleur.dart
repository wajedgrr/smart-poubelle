import 'dart:async';

import 'package:flutter/foundation.dart';

import 'etat.dart';
import 'liaison.dart';
import 'reglages.dart';

enum Connexion { aConfigurer, enCours, connectee, perdue }

/// Relie l'interface à la liaison Wi-Fi ou Bluetooth.
class Controleur extends ChangeNotifier {
  Controleur(this.reglages, {required this.alerter, Liaison Function(Reglages)? creer})
    : _creer = creer ?? _liaisonReelle,
      historique = reglages.historique;

  final Reglages reglages;
  final Future<void> Function(bool pleine, Reglages reglages) alerter;
  final Liaison Function(Reglages) _creer;

  Connexion connexion = Connexion.enCours;
  EtatPoubelle? etat;
  String? probleme;
  List<Mesure> historique;

  Liaison? _liaison;
  StreamSubscription<EtatPoubelle>? _ecoute;
  Timer? _nouvelEssai;

  static Liaison _liaisonReelle(Reglages r) =>
      r.bluetooth ? LiaisonBluetooth() : LiaisonWifi(r.adresse, r.cle);

  Future<void> connecter() async {
    await deconnecter();
    probleme = null;
    if (!reglages.bluetooth && reglages.adresse.isEmpty) {
      connexion = Connexion.aConfigurer;
      notifyListeners();
      return;
    }
    connexion = Connexion.enCours;
    notifyListeners();
    final liaison = _liaison = _creer(reglages);
    _ecoute = liaison.etats.listen(_recevoir, onError: _perdre);
    try {
      await liaison.demarrer();
    } catch (e) {
      if (identical(liaison, _liaison)) _perdre(e);
    }
  }

  Future<void> deconnecter() async {
    _nouvelEssai?.cancel();
    final ecoute = _ecoute, liaison = _liaison;
    _ecoute = null;
    _liaison = null;
    await ecoute?.cancel();
    await liaison?.arreter();
  }

  void _recevoir(EtatPoubelle e) {
    final premiere = connexion != Connexion.connectee;
    connexion = Connexion.connectee;
    probleme = null;
    etat = e;
    final n = e.niveau;
    if (n != null) _ajouter([Mesure(DateTime.now(), n)]);
    unawaited(alerter(e.pleine, reglages));
    if (premiere) unawaited(_chargerHistorique());
    notifyListeners();
  }

  void _perdre(Object erreur) {
    final etaitConnectee = connexion == Connexion.connectee;
    connexion = Connexion.perdue;
    probleme = erreur is ErreurLiaison ? erreur.message : 'Connexion interrompue.';
    // Le Wi-Fi réessaie seul toutes les 2 s ; le Bluetooth doit être relancé.
    if (reglages.bluetooth && etaitConnectee) {
      _nouvelEssai = Timer(const Duration(seconds: 5), connecter);
    }
    notifyListeners();
  }

  void _ajouter(List<Mesure> points) {
    final avant = historique.length;
    historique = fusionner(historique, points, DateTime.now());
    if (historique.length != avant) unawaited(reglages.setHistorique(historique));
  }

  Future<void> _chargerHistorique() async {
    try {
      _ajouter(await _liaison?.historique() ?? const []);
      notifyListeners();
    } catch (_) {
      // L'historique du téléphone reste affiché.
    }
  }

  /// Retourne un message d'erreur, ou null si la commande est acceptée.
  Future<String?> commander(String commande) async {
    final liaison = _liaison;
    if (liaison == null || connexion != Connexion.connectee) return 'Poubelle non connectée.';
    try {
      await liaison.commander(commande);
      return null;
    } catch (e) {
      return e is ErreurLiaison ? e.message : 'Commande non transmise.';
    }
  }

  Future<void> choisirBluetooth(bool bluetooth) async {
    await reglages.setBluetooth(bluetooth);
    await connecter();
  }
}
