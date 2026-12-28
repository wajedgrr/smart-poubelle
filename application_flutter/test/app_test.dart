import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_bin/controleur.dart';
import 'package:smart_bin/ecran_accueil.dart';
import 'package:smart_bin/etat.dart';
import 'package:smart_bin/liaison.dart';
import 'package:smart_bin/reglages.dart';

String json({
  String etat = 'FERME',
  String mode = 'AUTO',
  int niveau = 42,
  bool pleine = false,
  String erreur = 'AUCUNE',
}) =>
    '{"etat":"$etat","mode":"$mode","niveau":$niveau,"pleine":$pleine,"erreur":"$erreur","distance":180,"courant":0}';

class FausseLiaison implements Liaison {
  final flux = StreamController<EtatPoubelle>.broadcast(sync: true);
  final commandes = <String>[];
  @override
  Stream<EtatPoubelle> get etats => flux.stream;
  @override
  Future<void> demarrer() async => flux.add(EtatPoubelle.fromJson(json()));
  @override
  Future<void> commander(String c) async => commandes.add(c);
  @override
  Future<List<Mesure>> historique() async => const [];
  @override
  Future<void> arreter() async {}
}

Future<Reglages> reglages([Map<String, Object> v = const {'adresse': '192.168.1.50', 'cle': 'k'}]) {
  SharedPreferences.setMockInitialValues(v);
  return Reglages.charger();
}

void main() {
  test("lit l'état de l'ESP32", () {
    final e = EtatPoubelle.fromJson(json(niveau: -1, mode: 'MANUAL'));
    expect(e.niveau, isNull);
    expect(e.modeAuto, isFalse);
  });

  test("nettoie l'adresse saisie", () {
    expect(Reglages.nettoyerAdresse(' http://192.168.1.50/ '), '192.168.1.50');
  });

  test("fusionne l'historique sur 24 h", () {
    final t = DateTime(2026, 1, 2, 12);
    final h = fusionner(
      [
        Mesure(t.subtract(const Duration(hours: 30)), 1),
        Mesure(t.subtract(const Duration(hours: 1)), 2),
      ],
      [Mesure(t.subtract(const Duration(minutes: 58)), 3), Mesure(t, 4)],
      t,
    );
    expect(h.map((m) => m.niveau), [2, 4]);
  });

  test('Wi-Fi : clé et commande envoyées comme attendu par le programme ESP32', () async {
    final requetes = <http.Request>[];
    final l = LiaisonWifi(
      '192.168.1.50',
      'secret',
      client: MockClient((r) async {
        requetes.add(r);
        return http.Response(json(), 200);
      }),
    );
    await l.commander('OPEN');
    expect(requetes.first.url.toString(), 'http://192.168.1.50/api/command');
    expect(requetes.first.headers['X-Api-Key'], 'secret');
    expect(requetes.first.bodyFields, {'cmd': 'OPEN'});
    await l.arreter();
  });

  test('Wi-Fi : clé refusée', () async {
    final l = LiaisonWifi('a', 'x', client: MockClient((_) async => http.Response('{}', 401)));
    await expectLater(
      l.lire(),
      throwsA(isA<ErreurLiaison>().having((e) => e.message, 'message', contains('Clé'))),
    );
    await l.arreter();
  });

  test('sans adresse, demande la configuration', () async {
    final c = Controleur(await reglages({}), alerter: (_, _) async {});
    await c.connecter();
    expect(c.connexion, Connexion.aConfigurer);
  });

  testWidgets('tableau de bord : niveau, boutons, mode, pleine, erreur, perte', (t) async {
    t.view.physicalSize = const Size(1080, 2600);
    t.view.devicePixelRatio = 2.6;
    addTearDown(t.view.reset);
    final l = FausseLiaison();
    final c = Controleur(await reglages(), alerter: (_, _) async {}, creer: (_) => l);
    await t.pumpWidget(MaterialApp(home: EcranAccueil(c)));
    await c.connecter();
    await t.pump();
    expect(find.text('42 %'), findsOneWidget);
    await t.tap(find.text('OPEN'));
    await t.tap(find.text('CLOSE'));
    await t.tap(find.text('MANUAL'));
    expect(l.commandes, ['OPEN', 'CLOSE', 'MANUAL']);

    l.flux.add(
      EtatPoubelle.fromJson(json(niveau: 95, pleine: true, etat: 'ERREUR', erreur: 'SURINTENSITE')),
    );
    await t.pump();
    expect(find.text('Pleine'), findsOneWidget);
    expect(find.textContaining('bloqué'), findsOneWidget);

    l.flux.addError(const ErreurLiaison('Poubelle introuvable.'));
    await t.pump();
    expect(find.text('Poubelle introuvable.'), findsOneWidget);
    await t.tap(find.text('OPEN'), warnIfMissed: false);
    expect(l.commandes.length, 3, reason: 'bouton désactivé hors connexion');
  });
}
