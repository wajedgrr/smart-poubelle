import 'package:flutter/material.dart';

import 'controleur.dart';

class EcranReglages extends StatefulWidget {
  const EcranReglages(this.controleur, {super.key});
  final Controleur controleur;

  @override
  State<EcranReglages> createState() => _EcranReglagesState();
}

class _EcranReglagesState extends State<EcranReglages> {
  late final _adresse = TextEditingController(text: widget.controleur.reglages.adresse);
  late final _cle = TextEditingController(text: widget.controleur.reglages.cle);
  late bool _bluetooth = widget.controleur.reglages.bluetooth;

  @override
  void dispose() {
    _adresse.dispose();
    _cle.dispose();
    super.dispose();
  }

  Future<void> _enregistrer() async {
    final navigation = Navigator.of(context);
    await widget.controleur.reglages.setWifi(_adresse.text, _cle.text);
    navigation.pop();
    await widget.controleur.choisirBluetooth(_bluetooth);
  }

  Future<void> _calibrer() async {
    final messager = ScaffoldMessenger.of(context);
    final accord = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Calibrer à vide'),
        content: const Text('La poubelle doit être vide et le couvercle fermé.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Calibrer'),
          ),
        ],
      ),
    );
    if (accord != true) return;
    final erreur = await widget.controleur.commander('CAL_EMPTY');
    messager.showSnackBar(SnackBar(content: Text(erreur ?? 'Calibration envoyée.')));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Réglages')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Wi-Fi'), icon: Icon(Icons.wifi)),
              ButtonSegment(value: true, label: Text('Bluetooth'), icon: Icon(Icons.bluetooth)),
            ],
            selected: {_bluetooth},
            onSelectionChanged: (s) => setState(() => _bluetooth = s.first),
          ),
          const SizedBox(height: 8),
          if (_bluetooth)
            const Text(
              'À la première connexion, Android demande le code à 6 chiffres de secrets.h.',
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _adresse,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Adresse IP',
              hintText: '192.168.1.50',
              helperText: "Affichée en bas de l'écran OLED",
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _cle,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Clé API',
              helperText: 'Valeur API_KEY de secrets.h',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            "Application fermée, le niveau est vérifié par Wi-Fi environ toutes les 15 minutes, "
            "si le téléphone est sur le même réseau que la poubelle.",
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _enregistrer, child: const Text('Enregistrer')),
          const Divider(height: 40),
          OutlinedButton.icon(
            onPressed: _calibrer,
            icon: const Icon(Icons.straighten),
            label: const Text('Calibrer à vide'),
          ),
        ],
      ),
    ),
  );
}
