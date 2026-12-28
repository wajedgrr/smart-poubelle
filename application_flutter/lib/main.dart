import 'dart:async';

import 'package:flutter/material.dart';

import 'alertes.dart';
import 'controleur.dart';
import 'ecran_accueil.dart';
import 'reglages.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controleur = Controleur(await Reglages.charger(), alerter: traiterAlerte);
  runApp(Application(controleur));
  try {
    await preparerAlertes();
  } catch (e) {
    debugPrint('Notifications indisponibles : $e');
  }
}

class Application extends StatefulWidget {
  const Application(this.controleur, {super.key});
  final Controleur controleur;

  @override
  State<Application> createState() => _ApplicationState();
}

class _ApplicationState extends State<Application> {
  late final AppLifecycleListener _cycle;

  @override
  void initState() {
    super.initState();
    unawaited(widget.controleur.connecter());
    // En arrière-plan, la tâche périodique prend le relais.
    _cycle = AppLifecycleListener(
      onHide: widget.controleur.deconnecter,
      onShow: widget.controleur.connecter,
    );
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  static ThemeData _theme(Brightness b) => ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2A78D6), brightness: b),
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Smart Bin',
    debugShowCheckedModeBanner: false,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    home: EcranAccueil(widget.controleur),
  );
}
