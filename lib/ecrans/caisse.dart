import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../coeur/api.dart';
import '../coeur/veille.dart' show nouvelIdentifiant;
import '../interface/communs.dart';
import '../interface/marque.dart';
import '../interface/scanner.dart';

class Caisse extends StatefulWidget {
  const Caisse({super.key, required this.versCartes});
  final VoidCallback versCartes;
  @override
  State<Caisse> createState() => _CaisseState();
}

class _CaisseState extends State<Caisse> {
  late final session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
  late final String _id = session.emploi!['merchantId'];
  int _montant = 0;
  Map<String, dynamic>? _caisse;
  bool _lue = false;
  String? _achat; // même identifiant si on recommence après une coupure : jamais compté deux fois
  Timer? _minuterie;

  Map get _emploi => session.emplois.firstWhere((j) => j['merchantId'] == _id, orElse: () => session.emploi);
  bool get _gerant => const ['OWNER', 'MANAGER'].contains(_emploi['role']);
  bool get _autorisee => _caisse != null && _caisse!['bloquee'] != true;
  List get _ventes => _caisse?['ventes'] ?? const [];

  @override
  void initState() {
    super.initState();
    _envoyer();
    _minuterie = Timer.periodic(const Duration(seconds: 30), (_) => _envoyer());
  }

  @override
  void dispose() {
    _minuterie?.cancel();
    super.dispose();
  }

  Future<void> _relire() async {
    final c = await session.horsLigne.caisse(_id);
    if (mounted) setState(() { _caisse = c; _lue = true; });
  }

  /// La file reste intacte si le réseau manque : on réessaie plus tard.
  Future<void> _envoyer() async {
    await _relire();
    try {
      await session.horsLigne.envoyerVentes(_id);
    } on ErreurKado catch (_) {}
    await _relire();
  }

  Future<Map<String, dynamic>> _signer([String? client]) async {
    if (!_autorisee) {
      throw ErreurKado('PAS_AUTORISE', _gerant ? 'Autorisez d’abord cet appareil à travailler sans réseau.' : 'Cet appareil n’est pas encore autorisé sans réseau. Demandez au gérant.');
    }
    if (_montant > _emploi['maxAmount']) throw ErreurKado('AMOUNT_TOO_HIGH', 'Votre limite est de ${fcfa(_emploi['maxAmount'])}. Demandez à un responsable.');
    return session.horsLigne.vendre(commerce: _id, montant: _montant, matricule: _emploi['code'], client: client);
  }

  Future<void> _afficher() async {
    String qr, fin;
    String? ticketId;
    try {
      final r = await session.api.appeler('POST', '/cashier/tickets', {'amount': _montant});
      qr = r['qrUrl'];
      ticketId = r['ticketId']?.toString();
      fin = 'Valable jusqu\u2019\u00e0 ${heure(DateTime.parse(r['expiresAt']).toLocal())}.';
    } on ErreurKado catch (e) {
      if (!e.horsReseau) rethrow;
      qr = (await _signer())['jeton'];
      fin = 'Sans r\u00e9seau : le client a 3 jours pour l\u2019ajouter.';
    }
    if (!mounted) return;
    if (ticketId == null) {
      await _page('Faites scanner ce code', [FittedBox(fit: BoxFit.scaleDown, child: Text(fcfa(_montant), style: titre(34))), Qr(qr, sens: 'Code du ticket \u00e0 scanner par le client'), Text(fin, textAlign: TextAlign.center, style: const TextStyle(color: Couleurs.gris))]);
    } else {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (context) => _EcranTicket(ticketId: ticketId!, montant: _montant, qr: qr, fin: fin),
      ));
    }
    _fini();
  }
  Future<void> _page(String titre, List<Widget> enfants, {String bouton = 'Client suivant'}) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Titre(titre)),
          body: ListView(padding: marges(context, cote: 20, haut: 20), children: [
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 18, children: [...enfants, Bouton(bouton, action: () => Navigator.pop(context))]),
          ]),
        ),
      ));

  void _fini() {
    if (!mounted) return;
    setState(() { _montant = 0; _achat = null; });
    _envoyer();
  }

  Future<String?> _scanner(String titre, String type, String consigne) => Navigator.of(context).push(MaterialPageRoute<String>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Titre(titre)),
          body: ListView(padding: marges(context), children: [Scanner(types: type, consigne: consigne, lu: (j) => Navigator.pop(context, j))]),
        ),
      ));

  Future<void> _client() async {
    final jeton = await _scanner('Code du client', 'C', 'Le client ouvre Kado, puis « Mon code ».');
    if (jeton == null) return;
    final Map v;
    if (_autorisee) {
      final vente = await _signer(jeton);
      await _envoyer();
      v = _ventes.firstWhere((v) => v['n'] == vente['n']);
    } else {
      // Compte du caissier seul : le serveur enregistre la vente.
      try {
        v = {'etat': 'ENVOYEE', 'resultat': await session.horsLigne.crediter(_achat ??= nouvelIdentifiant(), _montant, jeton)};
      } on ErreurKado catch (e) {
        if (e.code == 'TICKET_USED') {
          _achat = null; // l'achat du client précédent avait bien été compté
          throw const ErreurKado('TICKET_USED', 'L’achat du client précédent était déjà compté. Scannez de nouveau ce client.');
        }
        throw e.horsReseau ? const ErreurKado('HORS_RESEAU', 'Pas de réseau. Scannez de nouveau le client : l’achat ne sera compté qu’une fois.') : e;
      }
    }
    final gain = (v['resultat']?['programs'] as List?)?.where((p) => p['gained'] > 0).firstOrNull;
    final (titreBilan, detail) = switch (v['etat']) {
      'REFUSEE' => ('Points non ajoutés', v['resultat']['message'] as String),
      'ENVOYEE' => (gain == null ? 'Achat enregistré, sans point' : '${unites(gain['gained'], gain['unit'])} pour ${v['resultat']['client']}', 'Achat de ${fcfa(_montant)}'),
      _ => ('Vente gardée', 'Le client recevra ses points au retour du réseau.'),
    };
    if (mounted) await _page('Caisse', [Text(titreBilan, textAlign: TextAlign.center, style: titre(26)), Text(detail, textAlign: TextAlign.center)]);
    _fini();
  }

  Future<void> _cadeau() async {
    final jeton = await _scanner('Code du cadeau', 'R', 'Le client ouvre son cadeau et vous montre le code.');
    if (jeton == null) return;
    final Map r;
    try {
      r = await session.api.appeler('POST', '/cashier/rewards', {'token': jeton});
    } on ErreurKado catch (e) {
      throw e.horsReseau ? const ErreurKado('HORS_RESEAU', 'Remettre un cadeau demande du réseau, pour qu’il ne serve qu’une fois.') : e;
    }
    if (!mounted) return;
    final plafond = r['reward']['maxDiscountAmount'];
    await _page('Cadeau à remettre', [
      Text(r['reward']['label'], textAlign: TextAlign.center, style: titre(28)),
      if (plafond != null) Text('Sans dépasser ${fcfa(plafond)}.', textAlign: TextAlign.center),
      const Text('Le cadeau est réservé pendant 10 minutes.', textAlign: TextAlign.center),
      Builder(builder: (context) => Bouton('Cadeau remis au client', genre: Genre.accent, action: () async {
            await session.api.appeler('POST', '/cashier/rewards/${r['rewardId']}/deliver');
            if (context.mounted) Navigator.pop(context);
          })),
    ], bouton: 'Annuler');
  }

  Future<void> _autoriser() async {
    // Une nouvelle autorisation repart d'une liste vide : les refus doivent avoir été vus avant.
    if (_ventes.any((v) => v['etat'] != 'ENVOYEE')) {
      annoncer(context, 'Regardez d’abord les ventes gardées, puis touchez « J’ai vu ».');
      return _voirVentes();
    }
    final nom = TextEditingController(text: 'Comptoir');
    final choisi = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Autoriser cet appareil'),
        content: Column(mainAxisSize: MainAxisSize.min, spacing: 16, children: [
          const Text('Il pourra donner des tickets au nom de votre commerce. Vous pouvez le bloquer à tout moment depuis le site, page « Caisses ».'),
          TextField(controller: nom, maxLength: 60, decoration: const InputDecoration(labelText: 'Son nom', counterText: '')),
          // Dans ce qui défile : téléphone couché et clavier ouvert, il reste trop peu de hauteur pour des boutons fixes.
          Align(
            alignment: Alignment.centerRight,
            child: OverflowBar(spacing: 8, overflowAlignment: OverflowBarAlignment.end, children: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
              TextButton(onPressed: () => Navigator.pop(context, nom.text.trim()), child: const Text('Autoriser')),
            ]),
          ),
        ]),
      ),
    );
    if (choisi == null || choisi.length < 2) return;
    try {
      await session.horsLigne.autoriserCaisse(_id, choisi);
      await _relire();
    } on ErreurKado catch (e) {
      if (mounted) annoncer(context, e.message);
    }
  }

  Future<void> _voirVentes() async => ouvrirPage(
        context,
        StatefulBuilder(
          builder: (context, redessiner) => Scaffold(
            appBar: AppBar(title: const Titre('Ventes gardées')),
            body: ListView(padding: marges(context), children: [
              Bouton('Envoyer maintenant', action: () async {
                await session.horsLigne.envoyerVentes(_id);
                await _relire();
                if (context.mounted) redessiner(() {});
              }),
              for (final v in _ventes.reversed)
                Rangee(
                  titre: fcfa(v['a']),
                  sous: v['etat'] == 'REFUSEE' ? v['resultat']['message'] : 'Vente n° ${v['n']}, ${quand(DateTime.fromMillisecondsSinceEpoch(v['t'] * 1000).toIso8601String())}',
                  fin: v['etat'] == 'REFUSEE'
                      ? TextButton(
                          onPressed: () async {
                            await session.horsLigne.oublierVente(_id, v['n']);
                            await _relire();
                            if (context.mounted) redessiner(() {});
                          },
                          child: const Text('J’ai vu'))
                      : Text(v['etat'] == 'ENVOYEE' ? 'Envoyée' : 'À envoyer', style: TextStyle(fontWeight: FontWeight.w600, color: v['etat'] == 'ENVOYEE' ? Couleurs.vertActif : Couleurs.ambre)),
                ),
            ]),
          ),
        ),
      );

  void _taper(String t) => setState(() {
        _montant = t.isEmpty ? _montant ~/ 10 : int.parse('$_montant$t').clamp(0, 10000000);
        _achat = null;
      });

  @override
  Widget build(BuildContext context) {
    final attente = _ventes.where((v) => v['etat'] == 'A_ENVOYER').length, refus = _ventes.where((v) => v['etat'] == 'REFUSEE').length;
    final actif = _emploi['status'] == 'ACTIVE';
    return Scaffold(
      appBar: AppBar(
        title: session.emplois.length < 2
            ? Titre(_emploi['merchant'])
            : DropdownButton<String>(
                value: _id, underline: const SizedBox.shrink(), isExpanded: true, itemHeight: null, style: titre(18, couleur: Couleurs.encre),
                selectedItemBuilder: (_) => [for (final j in session.emplois) SizedBox(height: 48, child: Titre(j['merchant']))],
                items: [for (final j in session.emplois) DropdownMenuItem(value: j['merchantId'], child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(j['merchant'])))],
                onChanged: (id) => session.choisirCommerce(id!),
              ),
        actions: [IconButton(onPressed: widget.versCartes, tooltip: 'Mes cartes', icon: const Icon(Icons.wallet_outlined))],
      ),
      body: ListView(padding: marges(context, haut: 4), children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: [
          if (!actif) Avis(Icons.hourglass_empty, _emploi['status'] == 'PENDING' ? 'Kado vérifie encore votre dossier. Vous pourrez donner des points après l’accord.' : 'Ce commerce ne peut pas donner de points pour le moment.'),
          if (attente + refus > 0)
            Avis(Icons.sync, [if (attente > 0) '$attente vente${attente > 1 ? 's' : ''} à envoyer', if (refus > 0) '$refus refusée${refus > 1 ? 's' : ''}'].join(', '), toucher: _voirVentes),
          Panneau(enfants: [
            const Text('Montant de l’achat', textAlign: TextAlign.center, style: TextStyle(color: Couleurs.gris)),
            SizedBox(height: 56, child: FittedBox(fit: BoxFit.scaleDown, child: Text(fcfa(_montant), style: titre(40)))), // hauteur fixe : les touches ne bougent pas pendant la saisie
          ]),
          GridView(
            shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.zero,
            // Hauteur de touche fixe : elle suit la taille du texte, pas la largeur de l'écran.
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 8, crossAxisSpacing: 8, mainAxisExtent: max(56, MediaQuery.textScalerOf(context).scale(24) * 1.5)),
            children: [
              for (final t in const ['1', '2', '3', '4', '5', '6', '7', '8', '9', '00', '0']) _Touche(onTap: () => _taper(t), child: Text(t, style: titre(24, poids: FontWeight.w700))),
              _Touche(onTap: () => _taper(''), child: const Icon(Icons.backspace_outlined, semanticLabel: 'Effacer le dernier chiffre')),
            ],
          ),
          Bouton('Afficher le code', genre: Genre.accent, icone: Icons.qr_code_2, action: _montant == 0 || !actif ? null : _afficher),
          Bouton('Scanner le client', genre: Genre.second, icone: Icons.qr_code_scanner, action: _montant == 0 || !actif ? null : _client),
          Bouton('Remettre un cadeau', genre: Genre.second, icone: Icons.card_giftcard, action: actif ? _cadeau : null),
          if (_autorisee)
            Text('Caisse « ${_caisse!['nom']} », prête sans réseau.', textAlign: TextAlign.center, style: const TextStyle(color: Couleurs.gris, fontSize: 13))
          else if (_lue && _gerant)
            Panneau(toucher: _autoriser, enfants: const [Rangee(debut: Icon(Icons.cloud_off_outlined), titre: 'Travailler sans réseau', sous: 'Autorisez cet appareil une fois, il pourra continuer pendant les coupures.', fin: Icon(Icons.chevron_right))]),
        ]),
      ]),
    );
  }
}

class _EcranTicket extends StatefulWidget {
  const _EcranTicket({required this.ticketId, required this.montant, required this.qr, required this.fin});
  final String ticketId;
  final int montant;
  final String qr;
  final String fin;
  @override
  State<_EcranTicket> createState() => _EcranTicketState();
}

class _EcranTicketState extends State<_EcranTicket> {
  Timer? _minuterie;
  bool _recu = false;
  bool _chargement = false;

  @override
  void initState() {
    super.initState();
    _verifier();
    _minuterie = Timer.periodic(const Duration(seconds: 3), (_) => _verifier());
  }

  @override
  void dispose() {
    _minuterie?.cancel();
    super.dispose();
  }

  Future<void> _verifier() async {
    if (_recu || _chargement) return;
    _chargement = true;
    try {
      final session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
      final r = await session.api.appeler('GET', '/cashier/tickets/${widget.ticketId}');
      if (mounted && r is Map && r['used'] == true) {
        setState(() => _recu = true);
        _minuterie?.cancel();
      }
    } on ErreurKado catch (_) {
      // On réessaiera au prochain tour.
    } finally {
      _chargement = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Titre('Faites scanner ce code')),
        body: ListView(
          padding: marges(context, cote: 20, haut: 20),
          children: [
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 18, children: [
              FittedBox(fit: BoxFit.scaleDown, child: Text(fcfa(widget.montant), style: titre(34))),
              if (_recu)
                Semantics(
                  liveRegion: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 22),
                    decoration: BoxDecoration(color: Couleurs.vert, borderRadius: BorderRadius.circular(28)),
                    child: Column(spacing: 8, children: [
                      const Icon(Icons.check_circle, color: Colors.white, size: 44),
                      Text('Points re\u00e7us', textAlign: TextAlign.center, style: titre(28, couleur: Colors.white)),
                      const Text('Le client a bien re\u00e7u ses points.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
                    ]),
                  ),
                )
              else ...[
                Qr(widget.qr, sens: 'Code du ticket \u00e0 scanner par le client'),
                Text(widget.fin, textAlign: TextAlign.center, style: const TextStyle(color: Couleurs.gris)),
                const Text('En attente du scan du client...', textAlign: TextAlign.center, style: TextStyle(color: Couleurs.gris)),
              ],
              Bouton(_recu ? 'Client suivant' : 'Fermer', action: () => Navigator.pop(context)),
            ]),
          ],
        ),
      );
}

class _Touche extends StatelessWidget {
  const _Touche({required this.onTap, required this.child});
  final VoidCallback onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(color: Colors.white, borderRadius: BorderRadius.circular(12), child: InkWell(borderRadius: BorderRadius.circular(12), onTap: onTap, child: Center(child: child)));
}
