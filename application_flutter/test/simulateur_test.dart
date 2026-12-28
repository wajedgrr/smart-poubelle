// Vraie liaison HTTP entre l'application et tests/simulateur_esp32.py.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_bin/liaison.dart';

void main() {
  test('Wi-Fi : cycle complet avec le simulateur', () async {
    final p = await Process.start(
      'python',
      ['-u', '../tests/simulateur_esp32.py', '--port', '8097'],
      environment: {'PYTHONIOENCODING': 'utf-8'},
    );
    addTearDown(p.kill);
    p.stderr.drain<void>();
    // L'écoute reste ouverte : la fermer ferait échouer les affichages du simulateur.
    final pret = Completer<void>();
    p.stdout.transform(utf8.decoder).listen((s) {
      if (s.contains('Adresse') && !pret.isCompleted) pret.complete();
    });
    await pret.future.timeout(const Duration(seconds: 15));

    final l = LiaisonWifi('127.0.0.1:8097', 'test');
    Future<void> attendre(String etat) async {
      for (var i = 0; i < 100; i++) {
        if ((await l.lire()).etat == etat) return;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      fail('état $etat jamais atteint');
    }

    expect((await l.lire()).niveau, 42);
    expect(await l.historique(), hasLength(80));
    await l.commander('OPEN');
    await attendre('OUVERT');
    await attendre('FERME'); // fermeture automatique
    await l.commander('MANUAL');
    expect((await l.lire()).modeAuto, isFalse);

    p.stdin.writeln('95');
    p.stdin.writeln('bloque');
    await p.stdin.flush();
    await attendre('ERREUR');
    final e = await l.lire();
    expect(e.pleine, isTrue);
    expect(e.erreur, 'SURINTENSITE');
    await expectLater(l.commander('INCONNU'), throwsA(isA<ErreurLiaison>()));

    final mauvaiseCle = LiaisonWifi('127.0.0.1:8097', 'faux');
    await expectLater(mauvaiseCle.lire(), throwsA(isA<ErreurLiaison>()));
    await mauvaiseCle.arreter();
    await l.arreter();
  }, timeout: const Timeout(Duration(seconds: 60)));
}
