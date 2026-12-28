import 'package:flutter/material.dart';

import 'etat.dart';

/// Niveau de remplissage sur 24 h. Toucher la courbe affiche la valeur.
class CourbeNiveau extends StatefulWidget {
  const CourbeNiveau(this.points, {super.key});
  final List<Mesure> points;

  @override
  State<CourbeNiveau> createState() => _CourbeNiveauState();
}

class _CourbeNiveauState extends State<CourbeNiveau> {
  double? _doigt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (widget.points.length < 2) {
      return SizedBox(
        height: 100,
        child: Center(
          child: Text(
            'La courbe apparaîtra après quelques mesures.',
            style: theme.textTheme.bodyMedium,
          ),
        ),
      );
    }
    void suivre(Offset p) => setState(() => _doigt = p.dx);
    return Semantics(
      label: 'Niveau sur 24 heures, dernière mesure ${widget.points.last.niveau} pour cent',
      child: GestureDetector(
        onTapDown: (d) => suivre(d.localPosition),
        onHorizontalDragUpdate: (d) => suivre(d.localPosition),
        child: CustomPaint(
          size: const Size(double.infinity, 190),
          painter: _Peintre(
            widget.points,
            _doigt,
            DateTime.now(),
            sombre: theme.brightness == Brightness.dark,
            style: theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant),
            grille: theme.colorScheme.outlineVariant,
            fond: theme.colorScheme.surfaceContainerLow,
          ),
        ),
      ),
    );
  }
}

class _Peintre extends CustomPainter {
  _Peintre(
    this.points,
    this.doigt,
    this.fin, {
    required this.sombre,
    required this.style,
    required this.grille,
    required this.fond,
  });

  final List<Mesure> points;
  final double? doigt;
  final DateTime fin;
  final bool sombre;
  final TextStyle style;
  final Color grille, fond;

  Color get texte => style.color!;

  static const _gauche = 40.0, _haut = 26.0, _bas = 22.0;

  void _ecrire(Canvas c, String s, Offset p, {double ancre = 0, bool gras = false}) {
    final t = TextPainter(
      text: TextSpan(
        text: s,
        style: gras ? style.copyWith(fontWeight: FontWeight.bold) : style,
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    t.paint(c, p - Offset(t.width * ancre, t.height / 2));
  }

  String _heure(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  void paint(Canvas canvas, Size size) {
    final droite = size.width - 8, bas = size.height - _bas;
    double x(DateTime d) => droite - fin.difference(d).inSeconds / 86400 * (droite - _gauche);
    double y(num n) => bas - n / 100 * (bas - _haut);

    final trait = Paint()
      ..color = grille
      ..strokeWidth = 1;
    for (final n in [0, 50, 100]) {
      canvas.drawLine(Offset(_gauche, y(n)), Offset(droite, y(n)), trait);
      _ecrire(canvas, '$n %', Offset(_gauche - 6, y(n)), ancre: 1);
    }
    for (final h in [24, 12, 0]) {
      _ecrire(
        canvas,
        h == 0 ? 'maintenant' : '−$h h',
        Offset(x(fin.subtract(Duration(hours: h))), size.height - 8),
        ancre: h == 24 ? 0 : (h == 12 ? 0.5 : 1),
      );
    }
    // Seuil d'alerte en pointillés.
    for (var px = _gauche; px < droite; px += 8) {
      canvas.drawLine(Offset(px, y(90)), Offset(px + 4, y(90)), trait..color = texte);
    }
    _ecrire(canvas, 'alerte 90 %', Offset(_gauche + 4, y(90) + 10));

    final bleu = Color(sombre ? 0xFF3987E5 : 0xFF2A78D6);
    final ligne = Path();
    for (final (i, m) in points.indexed) {
      // Plus d'une heure sans mesure : on ne relie pas les points.
      final coupe = i == 0 || m.date.difference(points[i - 1].date) > const Duration(hours: 1);
      coupe ? ligne.moveTo(x(m.date), y(m.niveau)) : ligne.lineTo(x(m.date), y(m.niveau));
    }
    canvas.drawPath(
      ligne,
      Paint()
        ..color = bleu
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );

    final d = doigt;
    final choisi = d == null
        ? points.last
        : points.reduce((a, b) => (x(a.date) - d).abs() <= (x(b.date) - d).abs() ? a : b);
    final p = Offset(x(choisi.date), y(choisi.niveau));
    if (d != null) {
      canvas.drawLine(Offset(p.dx, _haut), Offset(p.dx, bas), trait..color = texte);
      _ecrire(
        canvas,
        '${_heure(choisi.date)}  ${choisi.niveau} %',
        Offset(p.dx, 9),
        ancre: (p.dx - _gauche) / (droite - _gauche),
        gras: true,
      );
    }
    canvas.drawCircle(p, 6, Paint()..color = fond);
    canvas.drawCircle(p, 4, Paint()..color = bleu);
  }

  @override
  bool shouldRepaint(_Peintre ancien) => true;
}
