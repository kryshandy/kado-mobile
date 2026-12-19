import 'package:flutter/material.dart';

import '../coeur/api.dart';
import '../coeur/rappels.dart';
import '../interface/communs.dart';
import '../interface/marque.dart';

const _frequences = {'DAILY': 'Chaque jour', 'WEEKLY': 'Chaque semaine', 'MONTHLY': 'Chaque mois'};
const _jours = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
String _deux(int n) => n.toString().padLeft(2, '0');

/// Le client règle quand Kado a le droit de le prévenir. Les rappels arrivent dans la zone de notifications du téléphone.
class Rappels extends StatefulWidget {
  const Rappels({super.key});
  @override
  State<Rappels> createState() => _RappelsState();
}

class _RappelsState extends State<Rappels> {
  Future<void> Function()? _recharger;

  @override
  void initState() {
    super.initState();
    context.getInheritedWidgetOfExactType<Kado>()!.notifier!.veille.vu();
  }

  Future<void> _changer(Map<String, Object> choix) async {
    final session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
    try {
      // Un rappel activé sans l'accord du téléphone resterait muet : on le demande au même moment.
      if (choix['enabled'] == true || choix['nearby'] == true) await session.veille.systeme?.autoriserNotifications();
      await session.regler(choix);
      await _recharger?.call();
    } on ErreurKado catch (e) {
      if (mounted) annoncer(context, e.message);
    }
  }

  Future<void> _autoriser() async {
    final session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
    final systeme = session.veille.systeme!;
    if (!await systeme.autoriserNotifications()) {
      await systeme.ouvrirReglages(); // déjà refusé deux fois : le téléphone ne pose plus la question
      return;
    }
    await session.veille.rafraichir(session.compte);
    if (mounted) setState(() {});
  }

  /// Le Play Store exige que l'usage de la position soit expliqué avant la demande du téléphone.
  Future<void> _passage(bool oui) async {
    final systeme = context.getInheritedWidgetOfExactType<Kado>()!.notifier!.veille.systeme;
    if (!oui || systeme == null) return _changer({'nearby': oui});
    final accord = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Votre position, même application fermée'),
        content: const Text('Kado l’utilise pour vous prévenir quand vous passez près d’une boutique de vos cartes, même quand l’application est fermée. '
            'Elle reste sur votre téléphone : Kado ne la reçoit pas et ne la garde pas.\n\n'
            'Le téléphone va demander votre accord. Choisissez « Toujours autoriser ».'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Pas maintenant')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Continuer')),
        ],
      ),
    );
    if (accord != true) return;
    try {
      if (await systeme.autoriserPosition()) return _changer({'nearby': true});
      if (mounted) annoncer(context, 'Choisissez « Toujours autoriser » dans les réglages de position du téléphone.');
    } on ErreurKado catch (e) {
      if (mounted) annoncer(context, e.message);
    }
  }

  Widget _bascule(String nom, String aide, bool actif, ValueChanged<bool> changer) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: actif,
        onChanged: changer,
        title: Text(nom, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
        subtitle: Text(aide, style: const TextStyle(color: Couleurs.gris, fontSize: 13)),
      );

  Future<void> _heure(int h, int m) async {
    final choisie = await showTimePicker(context: context, initialTime: TimeOfDay(hour: h, minute: m), helpText: 'Entre 8 h et 20 h');
    if (choisie != null) await _changer({'time': '${_deux(choisie.hour)}:${_deux(choisie.minute)}'});
  }

  @override
  Widget build(BuildContext context) {
    final veille = Kado.de(context).veille;
    final texte = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Mes rappels')),
      body: Lecture('/me/reminders', montrer: (context, r, recharger) {
        _recharger = recharger;
        final suivant = r['next'];
        final [h, m] = (r['time'] as String).split(':').map(int.parse).toList();
        return [
          if ((r['enabled'] || r['nearby']) && veille.systeme != null && !veille.permis.notifications)
            Panneau(couleur: Couleurs.sable, enfants: [
              Text('Le téléphone bloque les notifications de Kado', style: texte.titleMedium),
              Bouton('Autoriser les notifications', action: _autoriser),
            ]),
          if (r['enabled'])
            Panneau(couleur: Couleurs.menthe, enfants: [
              Text('Prochain rappel', style: texte.titleMedium),
              if (suivant == null)
                const Text('Rien d’utile à vous dire pour le moment : vous ne serez pas dérangé.')
              else ...[
                Text('${dateEcrite(DateTime.parse(suivant['at']))} à ${_deux(h)} h ${_deux(m)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('${suivant['title']}. ${suivant['body']}'),
              ],
            ]),
          _Boutiques(_changer),
          Panneau(enfants: [
            Text('Quand', style: texte.titleMedium),
            _bascule('Recevoir des rappels', 'Un seul message, sur ce qui vous est le plus utile', r['enabled'], (v) => _changer({'enabled': v})),
            if (r['enabled']) ...[
              DropdownButtonFormField<String>(
                initialValue: r['frequency'],
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Fréquence'),
                items: [for (final MapEntry(:key, :value) in _frequences.entries) DropdownMenuItem(value: key, child: Text(value))],
                onChanged: (v) => _changer({'frequency': v!}),
              ),
              if (r['frequency'] != 'DAILY')
                DropdownButtonFormField<int>(
                  initialValue: r['weekday'],
                  isExpanded: true,
                  decoration: InputDecoration(labelText: r['frequency'] == 'MONTHLY' ? 'Le premier' : 'Le'),
                  items: [for (final (i, j) in _jours.indexed) DropdownMenuItem(value: i + 1, child: Text(j))],
                  onChanged: (v) => _changer({'weekday': v!}),
                ),
              Bouton('À ${_deux(h)} h ${_deux(m)}', genre: Genre.second, icone: Icons.schedule, action: () => _heure(h, m)),
              _bascule('Cadeaux qui expirent', '7 jours avant, puis la veille', r['gifts'], (v) => _changer({'gifts': v})),
              if (veille.permis.notifications && !veille.permis.heureExacte) ...[
                const Text('Pour économiser la batterie, votre téléphone peut retarder les rappels.', style: TextStyle(color: Couleurs.gris, fontSize: 13)),
                Bouton('Autoriser l’heure exacte', genre: Genre.second, action: veille.systeme!.autoriserHeureExacte),
              ],
            ],
          ]),
          Panneau(enfants: [
            Text('Quand je passe à côté', style: texte.titleMedium),
            _bascule('Me prévenir près d’une boutique', 'Au plus deux fois par jour, et une fois par semaine pour la même boutique', r['nearby'], _passage),
            if (r['nearby'] && veille.systeme != null && !veille.permis.position) ...[
              const Text('La position n’est pas toujours autorisée sur ce téléphone : aucune alerte n’arrivera.', style: TextStyle(color: Couleurs.ambre)),
              Bouton('Ouvrir les réglages du téléphone', genre: Genre.second, action: veille.systeme!.ouvrirReglages),
            ] else if (r['nearby'] && veille.systeme != null && !veille.permis.precise) ...[
              const Text('La précision de la localisation est coupée sur ce téléphone : aucune alerte n’arrivera.', style: TextStyle(color: Couleurs.ambre)),
              Bouton('Ouvrir les réglages de position', genre: Genre.second, action: veille.systeme!.ouvrirLocalisation),
            ],
            const Text('Votre position reste sur votre téléphone. Kado ne la reçoit jamais.', style: TextStyle(color: Couleurs.vert, fontSize: 13, fontWeight: FontWeight.w600)),
          ]),
          Panneau(enfants: [
            Text('Améliorer Kado', style: texte.titleMedium),
            _bascule('Garder mon activité', 'Ouvertures, rappels et passages signalés, pendant 180 jours. Jamais votre position. Désactiver efface tout.', r['activity'],
                (v) => _changer({'activity': v})),
          ]),
        ];
      }),
    );
  }
}

/// Aucune boutique autorisée : les rappels resteraient muets sans que le client comprenne pourquoi.
class _Boutiques extends StatelessWidget {
  const _Boutiques(this.changer);
  final Future<void> Function(Map<String, Object>) changer;

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: Kado.de(context).api.lireAvecCopie('/me/cards'),
        builder: (context, lu) {
          final List cartes = lu.data?.donnees ?? const [];
          if (cartes.isEmpty || cartes.any((c) => c['reminders'] == true)) return const SizedBox.shrink();
          return Panneau(couleur: Couleurs.sable, enfants: [
            const Text('Aucune boutique n’a votre accord pour les notifications.', style: TextStyle(color: Couleurs.ambre)),
            Bouton(cartes.length > 1 ? 'Autoriser mes ${cartes.length} boutiques' : 'Autoriser ma boutique', action: () => changer({'allShops': true})),
          ]);
        },
      );
}
