import 'package:flutter/material.dart';

import 'controleur.dart';
import 'courbe.dart';
import 'ecran_reglages.dart';
import 'etat.dart';

class EcranAccueil extends StatelessWidget {
  const EcranAccueil(this.controleur, {super.key});
  final Controleur controleur;

  void _reglages(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => EcranReglages(controleur)));

  Future<void> _commander(BuildContext context, String commande) async {
    final messager = ScaffoldMessenger.of(context);
    final erreur = await controleur.commander(commande);
    if (erreur != null) messager.showSnackBar(SnackBar(content: Text(erreur)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Smart Bin'),
      actions: [
        IconButton(
          tooltip: 'Réglages',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => _reglages(context),
        ),
      ],
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: controleur,
        builder: (context, _) {
          final connectee = controleur.connexion == Connexion.connectee;
          final etat = controleur.etat;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              _BandeauConnexion(controleur, onReglages: () => _reglages(context)),
              if (etat != null && etat.enErreur) _CarteErreur(etat),
              _CarteNiveau(etat, connectee),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final (commande, icone) in [
                    ('OPEN', Icons.lock_open),
                    ('CLOSE', Icons.lock_outline),
                  ]) ...[
                    if (commande == 'CLOSE') const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 60)),
                        onPressed: connectee ? () => _commander(context, commande) : null,
                        icon: Icon(icone),
                        label: Text(commande),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              _CarteMode(
                etat,
                onChange: connectee
                    ? (auto) => _commander(context, auto ? 'AUTO' : 'MANUAL')
                    : null,
              ),
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Remplissage sur 24 h', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      CourbeNiveau(controleur.historique),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class _BandeauConnexion extends StatelessWidget {
  const _BandeauConnexion(this.controleur, {required this.onReglages});
  final Controleur controleur;
  final VoidCallback onReglages;

  @override
  Widget build(BuildContext context) {
    final bluetooth = controleur.reglages.bluetooth;
    final moyen = bluetooth ? 'Bluetooth' : 'Wi-Fi';
    final (icone, texte) = switch (controleur.connexion) {
      Connexion.connectee => (
        bluetooth ? Icons.bluetooth_connected : Icons.wifi,
        'Connectée en $moyen',
      ),
      Connexion.enCours => (Icons.sync, 'Connexion en $moyen…'),
      Connexion.perdue => (Icons.cloud_off, controleur.probleme ?? 'Non connectée'),
      Connexion.aConfigurer => (Icons.settings_outlined, 'Indiquez comment joindre la poubelle.'),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icone, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(texte)),
          if (controleur.connexion == Connexion.perdue)
            TextButton(onPressed: controleur.connecter, child: const Text('Réessayer')),
          if (controleur.connexion == Connexion.aConfigurer)
            TextButton(onPressed: onReglages, child: const Text('Configurer')),
        ],
      ),
    );
  }
}

class _CarteErreur extends StatelessWidget {
  const _CarteErreur(this.etat);
  final EtatPoubelle etat;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: couleurs.errorContainer,
      child: ListTile(
        textColor: couleurs.onErrorContainer,
        iconColor: couleurs.onErrorContainer,
        leading: const Icon(Icons.warning_amber),
        title: const Text('Moteur arrêté'),
        subtitle: Text(etat.explicationErreur),
      ),
    );
  }
}

class _CarteNiveau extends StatelessWidget {
  const _CarteNiveau(this.etat, this.connectee);
  final EtatPoubelle? etat;
  final bool connectee;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final niveau = etat?.niveau;
    final pleine = etat?.pleine ?? false;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Niveau de remplissage', style: theme.textTheme.titleMedium),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(niveau == null ? '-- %' : '$niveau %', style: theme.textTheme.displayLarge),
                  if (pleine)
                    Chip(
                      avatar: Icon(Icons.delete, color: theme.colorScheme.onErrorContainer),
                      label: const Text('Pleine'),
                      labelStyle: TextStyle(color: theme.colorScheme.onErrorContainer),
                      backgroundColor: theme.colorScheme.errorContainer,
                      side: BorderSide.none,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: (niveau ?? 0) / 100,
              minHeight: 12,
              borderRadius: BorderRadius.circular(6),
              color: pleine ? theme.colorScheme.error : null,
            ),
            const SizedBox(height: 14),
            Text(
              connectee
                  ? 'Couvercle : ${etat?.libelle ?? '--'}'
                  : etat == null
                  ? 'En attente de la poubelle'
                  : 'Dernier état connu : ${etat!.libelle}',
              style: theme.textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }
}

class _CarteMode extends StatelessWidget {
  const _CarteMode(this.etat, {required this.onChange});
  final EtatPoubelle? etat;
  final ValueChanged<bool>? onChange;

  @override
  Widget build(BuildContext context) {
    final auto = etat?.modeAuto ?? true;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: true,
                  label: Text('AUTO'),
                  icon: Icon(Icons.back_hand_outlined),
                ),
                ButtonSegment(
                  value: false,
                  label: Text('MANUAL'),
                  icon: Icon(Icons.touch_app_outlined),
                ),
              ],
              selected: {auto},
              onSelectionChanged: onChange == null ? null : (s) => onChange!(s.first),
            ),
            const SizedBox(height: 10),
            Text(
              auto
                  ? "S'ouvre à l'approche de la main et se ferme après 5 secondes."
                  : 'Seuls les boutons OPEN et CLOSE commandent le couvercle.',
            ),
          ],
        ),
      ),
    );
  }
}
