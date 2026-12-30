import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:convert';

import '../coeur/api.dart';
import '../interface/communs.dart';
import '../interface/marque.dart';
import '../interface/papier.dart';
import 'rappels.dart';

const _groupes = [
  ('Pour vous reconnaître', [
    ('FIRST_NAME', 'Mon prénom', 'On vous accueille par votre prénom'),
    ('LAST_NAME', 'Mon nom', null),
    ('PHONE', 'Mon numéro', 'La boutique pourra vous appeler'),
    ('BIRTHDAY', 'Mon anniversaire', 'Le jour et le mois, jamais l’année'),
    ('SEX', 'Femme ou homme', null),
  ]),
  ('Pour vous écrire', [
    ('NOTIFICATIONS', 'Notifications', 'Rappels et cadeaux qui expirent'),
    ('SMS', 'SMS', 'Kado l’envoie, votre numéro reste caché'),
    ('WHATSAPP', 'WhatsApp', 'Kado l’envoie, votre numéro reste caché'),
  ]),
];

/// Le client choisit, boutique par boutique, et voit tout de suite ce que la boutique verra.
class Partage extends StatefulWidget {
  const Partage(this.commerce, {super.key});
  final Map commerce;
  @override
  State<Partage> createState() => _PartageState();
}

class _PartageState extends State<Partage> {
  Map? _partage;

  @override
  Widget build(BuildContext context) {
    final chemin = '/me/shops/${widget.commerce['id']}/sharing';
    final api = Kado.de(context).api;
    final texte = Theme.of(context).textTheme;
    Future<void> changer(Map<String, bool> choix) async {
      final r = await api.appeler('PATCH', chemin, choix);
      if (mounted) setState(() => _partage = r);
    }

    return Scaffold(
      appBar: AppBar(title: const Titre('Mon partage')),
      body: Lecture(chemin, montrer: (context, lu, _) {
        final partage = _partage ?? lu;
        final Map choix = partage['scopes'], vu = partage['seenByShop'];
        final details = [
          if (vu['phone'] != null) telephone(vu['phone']),
          if (vu['birthday'] != null) 'anniversaire le ${vu['birthday']}',
          if (vu['sex'] != null && vu['sex'] != '') vu['sex'] == 'F' ? 'femme' : 'homme',
        ].join(', ');
        return [
          Panneau(couleur: Palette.de(widget.commerce).fonce, enfants: [
            Text('${widget.commerce['name']} vous voit ainsi', style: const TextStyle(color: Colors.white)),
            Semantics(liveRegion: true, child: Panneau(enfants: [
              Rangee(debut: CircleAvatar(backgroundColor: Couleurs.vert, foregroundColor: Colors.white, child: Text((vu['label'] as String)[0])), titre: vu['label'], sous: details.isNotEmpty ? details : (choix['FIRST_NAME'] == true || choix['LAST_NAME'] == true) ? 'Rien d’autre sur vous' : 'Rien de personnel'),
            ])),
          ]),
          for (final (titreGroupe, lignes) in _groupes)
            Panneau(enfants: [
              Text(titreGroupe, style: texte.titleMedium),
              for (final (cle, nom, aide) in lignes)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero, value: choix[cle] == true, title: Text(nom, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                  subtitle: aide == null ? null : Text(aide, style: const TextStyle(color: Couleurs.gris, fontSize: 13)),
                  onChanged: (v) async {
                    try {
                      await changer({cle: v});
                    } on ErreurKado catch (e) {
                      if (context.mounted) annoncer(context, e.message);
                    }
                  },
                ),
            ]),
          const Text('Vos points ne dépendent jamais de ces choix.', textAlign: TextAlign.center, style: TextStyle(color: Couleurs.vert, fontWeight: FontWeight.w600)),
          Bouton('Ne plus rien partager ici', genre: Genre.danger, action: () => changer({for (final c in choix.keys) c as String: false})),
        ];
      }),
    );
  }
}

class _Partages extends StatelessWidget {
  const _Partages();
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Titre('Qui sait quoi sur vous')),
        body: Lecture('/me/cards', montrer: (context, cartes, _) => [
              const Text('Par défaut, une boutique ne connaît qu’un numéro de client et vos achats chez elle.', style: TextStyle(color: Couleurs.gris)),
              Panneau(enfants: [
                if (cartes.isEmpty) const Text('Aucune boutique pour le moment.'),
                for (final c in cartes) Rangee(debut: Vignette(c['merchant'], taille: 44), titre: c['merchant']['name'], toucher: () => ouvrirPage(context, Partage(c['merchant']))),
              ]),
            ]),
      );
}

class Profil extends StatelessWidget {
  const Profil({super.key});

  Future<void> _supprimer(BuildContext context) async {
    final session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
    final oui = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Supprimer mon compte ?'),
        content: const Text('Vos cartes, vos points et vos cadeaux seront perdus. Votre nom et votre numéro sont effacés tout de suite. Les boutiques gardent leurs ventes, sans savoir qu’elles viennent de vous.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Garder mon compte')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Supprimer', style: TextStyle(color: Couleurs.rouge))),
        ],
      ),
    );
    if (oui != true) return;
    await session.api.appeler('DELETE', '/me');
    await session.oublier();
  }

  @override
  Widget build(BuildContext context) {
    final session = Kado.de(context);
    final moi = session.moi!;
    final nom = [moi['firstName'], moi['lastName']].where((n) => (n ?? '') != '').join(' ');
    return Lecture('/me/devices',
        // Sans réseau, seule la liste des appareils manque : le reste du profil et la déconnexion restent là.
        entete: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 14, children: [
          Panneau(toucher: () => ouvrirPage(context, const _Informations()), enfants: [
            Rangee(debut: const CircleAvatar(backgroundColor: Couleurs.menthe, foregroundColor: Couleurs.vert, child: Icon(Icons.person)), titre: nom.isEmpty ? 'Mes informations' : nom, sous: telephone(moi['phone']), fin: const Icon(Icons.chevron_right)),
          ]),
          Panneau(toucher: () => ouvrirPage(context, const Rappels()), enfants: const [Rangee(debut: Icon(Icons.notifications_none), titre: 'Mes rappels', sous: 'Quand et pour quoi vous prévenir', fin: Icon(Icons.chevron_right))]),
          Panneau(toucher: () => ouvrirPage(context, const _Partages()), enfants: const [Rangee(debut: Icon(Icons.lock_outline), titre: 'Ce que je partage', sous: 'Vous choisissez pour chaque boutique', fin: Icon(Icons.chevron_right))]),
        ]),
        montrer: (context, appareils, recharger) => [
          Panneau(enfants: [
            Text('Mes appareils', style: Theme.of(context).textTheme.titleMedium),
            const Text('Téléphone perdu ? Bloquez-le. Tous vos appareils devront alors se reconnecter avec un code.', style: TextStyle(color: Couleurs.gris, fontSize: 13)),
            FutureBuilder(
              future: session.horsLigne.telephone(session.compte),
              builder: (context, ici) => Column(children: [
                for (final d in (appareils as List).where((d) => d['revokedAt'] == null))
                  Rangee(
                    debut: const Icon(Icons.smartphone), titre: d['label'], sous: 'depuis le ${jour(d['createdAt'])}',
                    fin: d['id'] == ici.data?.id
                        ? const Text('Celui-ci', style: TextStyle(color: Couleurs.vertActif, fontWeight: FontWeight.w600))
                        : TextButton(
                            onPressed: () async {
                              try {
                                await session.api.appeler('POST', '/me/devices/${d['id']}/revoke');
                                await recharger();
                              } on ErreurKado catch (e) {
                                if (context.mounted) annoncer(context, e.message);
                              }
                            },
                            child: const Text('Bloquer', style: TextStyle(color: Couleurs.rouge)),
                          ),
                  ),
              ]),
            ),
          ]),
        ],
        pied: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 14, children: [
          Bouton('Copier toutes mes données', genre: Genre.second, icone: Icons.copy_all_outlined, action: () async {
            final donnees = await session.api.appeler('GET', '/me/export');
            await Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('  ').convert(donnees)));
            if (context.mounted) annoncer(context, 'Vos données sont copiées. Collez-les où vous voulez.');
          }),
          Bouton('Me déconnecter', genre: Genre.second, action: session.quitter),
          Bouton('Supprimer mon compte', genre: Genre.danger, action: () => _supprimer(context)),
        ]));
  }
}

class _Informations extends StatefulWidget {
  const _Informations();
  @override
  State<_Informations> createState() => _InformationsState();
}

class _InformationsState extends State<_Informations> {
  late final Map _moi = context.getInheritedWidgetOfExactType<Kado>()!.notifier!.moi!;
  late final _prenom = TextEditingController(text: _moi['firstName']), _nom = TextEditingController(text: _moi['lastName']);
  late String? _naissance = _moi['birthDate'];
  late String _sexe = _moi['sex'] ?? '';

  @override
  void dispose() {
    _prenom.dispose();
    _nom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = Kado.de(context);
    return Scaffold(
      appBar: AppBar(title: const Titre('Mes informations')),
      body: ListView(padding: marges(context), children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [
          const Text('Elles sont facultatives, et visibles seulement des boutiques que vous choisissez.', style: TextStyle(color: Couleurs.gris)),
          TextField(controller: _prenom, maxLength: 60, decoration: const InputDecoration(labelText: 'Prénom', counterText: '')),
          TextField(controller: _nom, maxLength: 60, decoration: const InputDecoration(labelText: 'Nom', counterText: '')),
          Bouton(_naissance == null ? 'Ajouter ma date de naissance' : 'Né(e) le ${jour(_naissance!)} ${_naissance!.substring(0, 4)}', genre: Genre.second, icone: Icons.cake_outlined, action: () async {
            final petit = place(context) < 300 || MediaQuery.sizeOf(context).height < 500; // le calendrier n'y tient pas : on tape la date
            final d = await showDatePicker(context: context, helpText: 'Naissance', initialEntryMode: petit ? DatePickerEntryMode.inputOnly : DatePickerEntryMode.calendar, firstDate: DateTime(1920), lastDate: DateTime.now(), initialDate: DateTime.tryParse(_naissance ?? '') ?? DateTime(2000));
            if (d != null && mounted) setState(() => _naissance = d.toIso8601String().substring(0, 10));
          }),
          DropdownButtonFormField(
            initialValue: _sexe, isExpanded: true, isDense: false, decoration: champChoix('Sexe'), onChanged: (v) => _sexe = v ?? '',
            items: const [DropdownMenuItem(value: '', child: Text('Je préfère ne pas dire')), DropdownMenuItem(value: 'F', child: Text('Femme')), DropdownMenuItem(value: 'M', child: Text('Homme'))],
          ),
          Bouton('Enregistrer', action: () async {
            await session.api.appeler('PATCH', '/me', {'firstName': _prenom.text.trim(), 'lastName': _nom.text.trim(), 'birthDate': _naissance, 'sex': _sexe});
            await session.actualiser();
            if (context.mounted) Navigator.pop(context);
          }),
        ]),
      ]),
    );
  }
}
