import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:workmanager/workmanager.dart';

import 'liaison.dart';
import 'reglages.dart';

final _plugin = FlutterLocalNotificationsPlugin();

Future<void> _initialiser() => _plugin.initialize(
  settings: const InitializationSettings(android: AndroidInitializationSettings('ic_notification')),
);

/// Envoie une seule notification par remplissage.
Future<void> traiterAlerte(bool pleine, Reglages reglages) async {
  if (pleine == reglages.dejaAlerte) return;
  await reglages.setDejaAlerte(pleine);
  if (!pleine) return;
  await _plugin.show(
    id: 1,
    title: 'Poubelle pleine',
    body: 'Pensez à la vider.',
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails(
        'pleine',
        'Poubelle pleine',
        importance: Importance.high,
        priority: Priority.high,
      ),
    ),
  );
}

/// Application fermée : Android appelle cette fonction environ toutes les 15 min.
@pragma('vm:entry-point')
void tacheDeFond() {
  Workmanager().executeTask((_, _) async {
    final reglages = await Reglages.charger();
    if (reglages.adresse.isEmpty) return true;
    final liaison = LiaisonWifi(reglages.adresse, reglages.cle);
    try {
      final etat = await liaison.lire();
      await _initialiser();
      await traiterAlerte(etat.pleine, reglages);
    } catch (_) {
      // Hors de la maison ou poubelle éteinte : nouvel essai au prochain passage.
    } finally {
      await liaison.arreter();
    }
    return true;
  });
}

Future<void> preparerAlertes() async {
  await _initialiser();
  await _plugin
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.requestNotificationsPermission();
  await Workmanager().initialize(tacheDeFond);
  await Workmanager().registerPeriodicTask(
    'verifier-niveau',
    'verifier-niveau',
    frequency: const Duration(minutes: 15), // minimum autorisé par Android
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );
}
