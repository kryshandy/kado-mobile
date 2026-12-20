import 'package:flutter/material.dart';

abstract final class Couleurs {
  static const vert = Color(0xFF016146), vertActif = Color(0xFF0C835F), orange = Color(0xFFF5A000), rouge = Color(0xFFDB102B);
  static const nuit = Color(0xFF06281E), encre = Color(0xFF12211B), gris = Color(0xFF5A6963), trait = Color(0xFFE3EAE6);
  static const menthe = Color(0xFFE8F3EC), sable = Color(0xFFFFF3DB), rose = Color(0xFFFFF0F1), fond = Color(0xFFF4F7F5);
  static const surOrange = Color(0xFF3A2600), ambre = Color(0xFF7A4B00);
  static Color lire(String hexa) => Color(int.parse('FF${hexa.substring(1)}', radix: 16));
}

TextStyle titre(double taille, {FontWeight poids = FontWeight.w800, Color? couleur}) =>
    TextStyle(fontFamily: 'Montserrat', fontSize: taille, fontWeight: poids, height: 1.2, color: couleur);

final themeKado = () {
  final base = ThemeData(
    fontFamily: 'Poppins',
    scaffoldBackgroundColor: Couleurs.fond,
    colorScheme: ColorScheme.fromSeed(seedColor: Couleurs.vert).copyWith(
      primary: Couleurs.vert, onPrimary: Colors.white, secondary: Couleurs.orange, onSecondary: Couleurs.surOrange,
      error: Couleurs.rouge, surface: Colors.white, onSurface: Couleurs.encre, onSurfaceVariant: Couleurs.gris, outline: Couleurs.trait,
    ),
  );
  const forme = StadiumBorder();
  const bouton = TextStyle(fontFamily: 'Poppins', fontSize: 15, fontWeight: FontWeight.w600);
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: Couleurs.encre, displayColor: Couleurs.encre).copyWith(
          headlineMedium: titre(26, couleur: Couleurs.encre),
          titleLarge: titre(20, couleur: Couleurs.encre),
          titleMedium: titre(17, poids: FontWeight.w700, couleur: Couleurs.encre),
        ),
    appBarTheme: AppBarTheme(
      backgroundColor: Couleurs.fond, surfaceTintColor: Colors.transparent, foregroundColor: Couleurs.encre, centerTitle: false,
      titleTextStyle: titre(20, couleur: Couleurs.encre),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(64, 52), shape: forme, textStyle: bouton)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size(64, 52), shape: forme, textStyle: bouton, foregroundColor: Couleurs.vert, side: const BorderSide(color: Couleurs.vert, width: 1.5)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: Colors.white, contentPadding: const EdgeInsets.all(16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Couleurs.trait)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Couleurs.trait)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white, indicatorColor: Couleurs.menthe, surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith((e) => TextStyle(
            fontFamily: 'Poppins', fontSize: 12, fontWeight: FontWeight.w500,
            color: e.contains(WidgetState.selected) ? Couleurs.vert : Couleurs.gris)),
      iconTheme: WidgetStateProperty.resolveWith((e) => IconThemeData(color: e.contains(WidgetState.selected) ? Couleurs.vert : Couleurs.gris)),
    ),
    datePickerTheme: DatePickerThemeData(headerHeadlineStyle: titre(16)),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((e) => e.contains(WidgetState.selected) ? Couleurs.vert : Colors.white),
      thumbColor: WidgetStateProperty.resolveWith((e) => e.contains(WidgetState.selected) ? Colors.white : Couleurs.gris),
      trackOutlineColor: WidgetStateProperty.resolveWith((e) => e.contains(WidgetState.selected) ? Couleurs.vert : Couleurs.gris),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating, backgroundColor: Couleurs.nuit,
      contentTextStyle: TextStyle(fontFamily: 'Poppins', color: Colors.white), shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
    ),
  );
}();

/// Ruban et boucles du logo, tracés dans un carré de 100.
Path _boucles() => Path()
  ..moveTo(37, 50)..cubicTo(37, 29, 52, 16, 82, 16)..cubicTo(82, 37, 66, 50, 37, 50)..close()
  ..moveTo(37, 50)..cubicTo(66, 50, 82, 63, 82, 84)..cubicTo(52, 84, 37, 71, 37, 50)..close();
final _tampon = Path()..moveTo(2, 22)..cubicTo(2, 10, 9, 2, 22, 2)..cubicTo(22, 14, 14, 22, 2, 22)..close();

class _Symbole extends CustomPainter {
  const _Symbole();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100);
    canvas.clipRRect(RRect.fromLTRBR(0, 0, 100, 100, const Radius.circular(24)));
    canvas.drawColor(Couleurs.vert, BlendMode.src);
    final orange = Paint()..color = Couleurs.orange;
    canvas..drawRect(const Rect.fromLTRB(22, 0, 37, 100), orange)..drawPath(_boucles(), orange);
  }

  @override
  bool shouldRepaint(_) => false;
}

class Logo extends StatelessWidget {
  const Logo({super.key, this.taille = 34});
  final double taille;
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Kado',
        excludeSemantics: true,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          CustomPaint(size: Size.square(taille), painter: const _Symbole()),
          SizedBox(width: taille * .25),
          Text('kado', style: titre(taille * .85, couleur: Couleurs.vert).copyWith(letterSpacing: -.5)),
        ]),
      );
}

class _Ruban extends CustomPainter {
  const _Ruban();
  @override
  void paint(Canvas canvas, Size size) {
    final blanc = Paint()..color = Colors.white.withValues(alpha: .16);
    canvas.clipRect(Offset.zero & size);
    final e = size.height.clamp(0, 170) / 70;
    canvas..translate(size.width - 62 * e, -15 * e)..scale(e);
    canvas..drawRect(const Rect.fromLTRB(0, 0, 14, 999), blanc)..translate(-22, 0)..drawPath(_boucles(), blanc);
  }

  @override
  bool shouldRepaint(_) => false;
}

class _Tampon extends CustomPainter {
  const _Tampon(this.plein);
  final bool plein;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    canvas.drawPath(_tampon, Paint()
      ..color = plein ? Couleurs.orange : Colors.white
      ..style = plein ? PaintingStyle.fill : PaintingStyle.stroke
      ..strokeWidth = 1.8);
  }

  @override
  bool shouldRepaint(_Tampon ancien) => ancien.plein != plein;
}

/// La carte de fidélité : la couleur du commerce, sa règle, et où en est le client.
class Carte extends StatelessWidget {
  const Carte({super.key, required this.commerce, this.programme, this.toucher});
  final Map commerce;
  final Map? programme;
  final VoidCallback? toucher;

  @override
  Widget build(BuildContext context) {
    final p = programme;
    final valeur = (p?['value'] ?? 0) as num, suite = (p?['next'] ?? 1) as num;
    const blanc = TextStyle(color: Colors.white);
    return Semantics(
      button: toucher != null,
      child: Material(
        color: Couleurs.lire(commerce['color']),
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: toucher,
          child: CustomPaint(
            painter: const _Ruban(),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 156),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(commerce['name'], style: titre(18, couleur: Colors.white)),
                    const SizedBox(height: 4),
                    Padding(padding: const EdgeInsets.only(right: 90), child: Text(souder(p?['text'] ?? 'Pas encore de règle de fidélité'), style: blanc)),
                  ]),
                  if (p != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: LayoutBuilder(builder: (context, limites) {
                        final avancee = p['unit'] == 'STAMPS' && suite <= 10
                            ? Wrap(spacing: 6, runSpacing: 6, children: [for (var i = 0; i < suite; i++) CustomPaint(size: const Size.square(20), painter: _Tampon(i < valeur))])
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(99),
                                child: LinearProgressIndicator(value: (valeur / suite).clamp(0, 1).toDouble(), minHeight: 8, color: Couleurs.orange, backgroundColor: Colors.white30),
                              );
                        final ecrit = '${nombre(valeur)} sur ${nombre(suite)}';
                        final total = Text(ecrit, style: blanc.copyWith(fontWeight: FontWeight.w600));
                        // Un grand montant ou un texte agrandi passe sous la barre, au lieu de sortir de la carte.
                        if (ecrit.length * MediaQuery.textScalerOf(context).scale(9) > limites.maxWidth * .6) {
                          return Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [avancee, total]);
                        }
                        return Row(spacing: 14, children: [Expanded(child: avancee), total]);
                      }),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// --- Écritures ---

/// « 12 500 » ne doit pas se couper entre deux lignes.
String souder(String t) => t.replaceAllMapped(RegExp(r'(\d) (?=\d{3}|FCFA|%)'), (m) => '${m[1]}\u00a0');
String nombre(num n) => n.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => '\u00a0');
String fcfa(num n) => '${nombre(n)}\u00a0FCFA';
String unites(num n, String unite) => unite == 'CUMULATIVE_AMOUNT' ? fcfa(n) : '${nombre(n)} ${unite == 'STAMPS' ? 'tampon' : 'point'}${n.abs() > 1 ? 's' : ''}';
const _mois = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'];
String jour(String iso) => switch (DateTime.parse(iso).toLocal()) { final d => '${d.day} ${_mois[d.month - 1]}' };
String telephone(String n) => n.replaceFirstMapped(RegExp(r'^\+237(\d)(\d\d)(\d\d)(\d\d)(\d\d)$'), (m) => '${m[1]} ${m[2]} ${m[3]} ${m[4]} ${m[5]}');
String heure(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
String quand(String iso) => '${jour(iso)} à ${heure(DateTime.parse(iso).toLocal())}';
