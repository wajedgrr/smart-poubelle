import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:universal_ble/universal_ble.dart';

import 'etat.dart';

/// Erreur dont le message peut être montré à l'utilisateur.
class ErreurLiaison implements Exception {
  const ErreurLiaison(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Moyen de communication avec l'ESP32.
abstract class Liaison {
  /// États reçus ; une erreur signifie que la connexion est perdue.
  Stream<EtatPoubelle> get etats;
  Future<void> demarrer();

  /// OPEN, CLOSE, AUTO, MANUAL ou CAL_EMPTY.
  Future<void> commander(String commande);
  Future<List<Mesure>> historique();
  Future<void> arreter();
}

// ==================== WI-FI ====================
class LiaisonWifi implements Liaison {
  LiaisonWifi(this.adresse, this.cle, {http.Client? client}) : _client = client ?? http.Client();

  final String adresse;
  final String cle;
  final http.Client _client;
  final _etats = StreamController<EtatPoubelle>.broadcast();
  Timer? _minuterie;
  bool _enCours = false;

  @override
  Stream<EtatPoubelle> get etats => _etats.stream;

  /// Une seule lecture ; sert aussi à la vérification en arrière-plan.
  Future<EtatPoubelle> lire() async => EtatPoubelle.fromJson(await _appeler('GET', '/api/status'));

  @override
  Future<void> demarrer() async {
    _minuterie = Timer.periodic(const Duration(seconds: 2), (_) => _actualiser());
    await _actualiser();
  }

  Future<void> _actualiser() async {
    if (_enCours) return; // la requête précédente n'est pas terminée
    _enCours = true;
    try {
      final etat = await lire();
      if (!_etats.isClosed) _etats.add(etat);
    } catch (e) {
      if (!_etats.isClosed) _etats.addError(e);
    } finally {
      _enCours = false;
    }
  }

  @override
  Future<void> commander(String commande) async {
    await _appeler('POST', '/api/command', {'cmd': commande});
    await _actualiser();
  }

  @override
  Future<List<Mesure>> historique() async {
    final maintenant = DateTime.now();
    final points = jsonDecode(await _appeler('GET', '/api/history')) as List;
    return [
      for (final p in points)
        Mesure(maintenant.subtract(Duration(seconds: p['age'] as int)), p['niveau'] as int),
    ];
  }

  Future<String> _appeler(String methode, String chemin, [Map<String, String>? corps]) async {
    final http.Response r;
    try {
      final url = Uri.http(adresse, chemin);
      final entetes = {'X-Api-Key': cle};
      r =
          await (methode == 'GET'
                  ? _client.get(url, headers: entetes)
                  : _client.post(url, headers: entetes, body: corps))
              .timeout(const Duration(seconds: 5));
    } catch (_) {
      throw const ErreurLiaison(
        "Poubelle introuvable. Vérifiez l'adresse et que le téléphone est sur le même Wi-Fi.",
      );
    }
    return switch (r.statusCode) {
      200 => r.body,
      401 => throw const ErreurLiaison('Clé API refusée. Vérifiez les réglages.'),
      400 => throw const ErreurLiaison("Commande refusée par la poubelle."),
      _ => throw ErreurLiaison('Réponse inattendue (${r.statusCode}).'),
    };
  }

  @override
  Future<void> arreter() async {
    _minuterie?.cancel();
    _client.close();
    await _etats.close();
  }
}

// ==================== BLUETOOTH LE ====================
class LiaisonBluetooth implements Liaison {
  static const _service = '7a1e0001-5b1c-4c0e-9d3a-2f6b8c4d1e00';
  static const _etat = '7a1e0002-5b1c-4c0e-9d3a-2f6b8c4d1e00';
  static const _ordre = '7a1e0003-5b1c-4c0e-9d3a-2f6b8c4d1e00';

  final _etats = StreamController<EtatPoubelle>.broadcast();
  final _abonnements = <StreamSubscription<Object?>>[];
  String? _id;
  bool _arrete = false;

  @override
  Stream<EtatPoubelle> get etats => _etats.stream;

  @override
  Future<void> demarrer() async {
    try {
      await UniversalBle.requestPermissions();
    } catch (_) {
      throw const ErreurLiaison('Autorisez le Bluetooth pour cette application.');
    }
    if (await UniversalBle.getBluetoothAvailabilityState() != AvailabilityState.poweredOn) {
      throw const ErreurLiaison('Activez le Bluetooth du téléphone.');
    }
    final id = await _chercher();
    _verifierActif();
    _id = id;
    try {
      await UniversalBle.connect(id, timeout: const Duration(seconds: 20));
      _verifierActif();
      _abonnements.add(
        UniversalBle.connectionStream(id).listen((connecte) {
          if (!connecte) _signaler(const ErreurLiaison('Connexion Bluetooth perdue.'));
        }),
      );
      // Sans MTU agrandi, les notifications sont tronquées : voir _recevoir.
      try {
        await UniversalBle.requestMtu(id, 247);
      } catch (_) {}
      await UniversalBle.discoverServices(id);
      if (await UniversalBle.isPaired(id) != true) {
        // Android demande ici le code BLE_PASSKEY de secrets.h.
        await UniversalBle.pair(id, timeout: const Duration(seconds: 60));
      }
      _verifierActif();
      _abonnements.add(
        UniversalBle.characteristicValueStream(
          id,
          _etat,
        ).listen((valeur) => _recevoir(utf8.decode(valeur, allowMalformed: true))),
      );
      await UniversalBle.subscribeNotifications(id, _service, _etat);
      await _lire();
    } on ErreurLiaison {
      rethrow;
    } catch (_) {
      throw const ErreurLiaison("Connexion Bluetooth impossible. Vérifiez le code d'appairage.");
    }
  }

  Future<String> _chercher() async {
    final trouve = Completer<String>();
    final ecoute = UniversalBle.scanStream.listen((appareil) {
      if (!trouve.isCompleted) trouve.complete(appareil.deviceId);
    });
    try {
      await UniversalBle.startScan(scanFilter: ScanFilter(withServices: [_service]));
      return await trouve.future.timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const ErreurLiaison('Poubelle introuvable en Bluetooth. Rapprochez-vous.');
    } finally {
      await ecoute.cancel();
      await UniversalBle.stopScan();
    }
  }

  void _verifierActif() {
    if (_arrete) throw const ErreurLiaison('Connexion annulée.');
  }

  void _signaler(Object erreur) {
    if (!_etats.isClosed) _etats.addError(erreur);
  }

  void _recevoir(String texte) {
    final EtatPoubelle etat;
    try {
      etat = EtatPoubelle.fromJson(texte);
    } on FormatException {
      // Message tronqué : la lecture, elle, renvoie toujours l'état complet.
      _lire().catchError(_signaler);
      return;
    }
    if (!_etats.isClosed) _etats.add(etat);
  }

  Future<void> _lire() async {
    final etat = EtatPoubelle.fromJson(utf8.decode(await UniversalBle.read(_id!, _service, _etat)));
    if (!_etats.isClosed) _etats.add(etat);
  }

  @override
  Future<void> commander(String commande) async {
    try {
      await UniversalBle.write(_id!, _service, _ordre, utf8.encode(commande));
    } catch (_) {
      throw const ErreurLiaison("La commande n'a pas été transmise.");
    }
  }

  /// L'historique de l'ESP32 n'est disponible qu'en Wi-Fi.
  @override
  Future<List<Mesure>> historique() async => const [];

  @override
  Future<void> arreter() async {
    _arrete = true;
    for (final a in _abonnements) {
      await a.cancel();
    }
    final id = _id;
    if (id != null) {
      try {
        await UniversalBle.disconnect(id);
      } catch (_) {}
    }
    await _etats.close();
  }
}
