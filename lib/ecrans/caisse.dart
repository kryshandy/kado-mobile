import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../coeur/api.dart';
import '../coeur/veille.dart' show nouvelIdentifiant;
import '../interface/communs.dart';
import '../interface/marque.dart';
import '../interface/mouvement.dart';
import '../interface/papier.dart';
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
      if (!_autorisee) throw ErreurKado(e.code, '${e.message} Pour vendre pendant une coupure, autorisez d’abord cet appareil à travailler sans réseau.');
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
          body: ListView(padding: marges(context), children: [Scanner(types: type, consigne: consigne, lu: (j) { if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context, j); })]),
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
      'ENVOYEE' => (gain == null ? 'Achat enregistré, sans point' : bilanGain(gain, v['resultat']['client']), 'Achat de ${fcfa(_montant)}'),
      _ => ('Vente gardée', 'Kado la vérifiera au retour du réseau. Les points ne sont pas encore comptés.'),
    };
    if (mounted) await _page('Caisse', [_Bilan(titreBilan, detail, reussi: v['etat'] == 'ENVOYEE')]);
    _fini();
  }

  Future<void> _cadeau() async {
    final jeton = await _scanner('Code du cadeau', 'R', 'Le client ouvre son cadeau et vous montre le code.');
    if (jeton == null) return;
    final Map r;
    try {
      r = await session.api.appeler('POST', '/cashier/rewards', {'token': jeton});
    } on ErreurKado catch (e) {
      throw e.horsReseau ? const ErreurKado('HORS_RESEAU', 'Remettre un cadeau demande du réseau, pour qu’il ne serve qu’une fois. S’il était déjà scanné, il revient dans 10 minutes.') : e;
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _Remise(r['rewardId'].toString(), r['reward'], montant: _montant)));
    _fini();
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
        HapticFeedback.selectionClick();
        _montant = t.isEmpty ? _montant ~/ 10 : int.parse('$_montant$t').clamp(0, 10000000);
        _achat = null;
      });

  List<Widget> _secondaires(bool actif) => [
        Bouton('Scanner le client', genre: Genre.second, icone: Icons.qr_code_scanner, action: _montant == 0 || !actif ? null : _client),
        Bouton('Remettre un cadeau', genre: Genre.second, icone: Icons.card_giftcard, action: actif ? _cadeau : null),
      ];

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
          if (place(context) >= 340)
            Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [for (final b in _secondaires(actif)) Expanded(child: b)])
          else ..._secondaires(actif),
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
  Map? _recu; // le bilan du serveur, dès que le client a scanné
  bool _chargement = false, _passe = false, _expire = false;
  Timer? _limite;

  @override
  void initState() {
    super.initState();
    // Compté ici : l'horloge de la caisse peut être fausse.
    _limite = Timer(const Duration(minutes: 10), () {
      if (_recu != null) return;
      setState(() => _passe = true);
      _verifier();
    });
    _minuterie = Timer.periodic(const Duration(seconds: 3), (_) => _verifier());
  }

  @override
  void dispose() {
    _limite?.cancel();
    _minuterie?.cancel();
    super.dispose();
  }

  Future<void> _verifier() async {
    if (_recu != null || _chargement || !auPremierPlan) return;
    _chargement = true;
    final passe = _passe;
    try {
      final r = await context.getInheritedWidgetOfExactType<Kado>()!.notifier!.api.appeler('GET', '/cashier/tickets/${widget.ticketId}');
      if (mounted && r is Map && r['used'] == true) {
        HapticFeedback.mediumImpact();
        setState(() => _recu = r);
        _minuterie?.cancel();
      } else if (mounted && passe) {
        // Seule une réponse demandée après l'échéance prouve que personne n'a scanné à temps.
        setState(() => _expire = true);
        _minuterie?.cancel();
      }
    } on ErreurKado catch (_) {
      // On réessaiera au prochain tour.
    } finally {
      _chargement = false;
    }
  }

  Future<void> _annuler() async {
    try {
      await context.getInheritedWidgetOfExactType<Kado>()!.notifier!.api.appeler('DELETE', '/cashier/tickets/${widget.ticketId}');
    } on ErreurKado catch (e) {
      if (e.code == 'TICKET_USED') return _verifier(); // le client a été plus rapide : on montre son bilan
      if (e.horsReseau) throw const ErreurKado('HORS_RESEAU', 'Pas de réseau. Le code s’arrête seul au bout de 10 minutes.');
      rethrow;
    }
    // « Client suivant » a pu fermer la page pendant la demande.
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      annoncer(context, 'Code annulé. Il ne donne plus rien.');
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recu = _recu, gain = (recu?['programs'] as List?)?.where((p) => p['gained'] > 0).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: Titre(recu != null ? 'Achat compté' : _passe ? 'Code expiré' : 'Faites scanner ce code')),
      body: ListView(padding: marges(context, cote: 20, haut: 20), children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 18, children: [
          if (recu != null)
            _Bilan(gain == null ? 'Achat enregistré, sans point' : bilanGain(gain, recu['client'] ?? 'le client'), 'Achat de ${fcfa(widget.montant)}')
          else if (_expire)
            const _Bilan('Ce code a expiré', 'Personne ne l’a scanné. Tapez de nouveau le montant pour en afficher un autre.', reussi: false)
          else if (_passe)
            const _Bilan('Vérification en attente', 'Le client a peut-être scanné à temps. Attendez le réseau avant de refaire un code.', reussi: false)
          else ...[
            FittedBox(fit: BoxFit.scaleDown, child: Text(fcfa(widget.montant), style: titre(34))),
            Qr(widget.qr, sens: 'Code du ticket à scanner par le client'),
            Text(widget.fin, textAlign: TextAlign.center, style: const TextStyle(color: Couleurs.gris)),
            const Text('En attente du scan du client…', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w500)),
          ],
          Bouton('Client suivant', action: () => Navigator.pop(context)),
          if (recu == null && !_passe) Bouton('Annuler ce code', genre: Genre.danger, action: _annuler),
        ]),
      ]),
    );
  }
}

String bilanGain(Map gain, String client) => '${unites(gain['gained'], gain['unit'])} pour $client';

/// Un résultat lisible à un mètre, pour la caisse.
class _Bilan extends StatelessWidget {
  const _Bilan(this.quoi, this.detail, {this.reussi = true});
  final String quoi, detail;
  final bool reussi;
  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 22),
          decoration: BoxDecoration(color: reussi ? Couleurs.vert : Couleurs.sable, borderRadius: BorderRadius.circular(24)),
          child: Column(spacing: 10, children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: .4, end: 1), duration: duree(context, 420), curve: ressort,
              builder: (_, t, enfant) => Transform.scale(scale: t, child: enfant),
              child: Icon(reussi ? Icons.check_circle : Icons.info_outline, color: reussi ? Couleurs.orange : Couleurs.ambre, size: 56),
            ),
            Text(quoi, textAlign: TextAlign.center, style: titre(26, couleur: reussi ? Colors.white : Couleurs.encre)),
            Text(detail, textAlign: TextAlign.center, style: TextStyle(color: reussi ? Colors.white : Couleurs.encre)),
          ]),
        ),
      );
}

/// Un cadeau à remettre. Kado calcule la remise, et se ferme tout seul si le client confirme de son côté.
class _Remise extends StatefulWidget {
  const _Remise(this.id, this.cadeau, {required this.montant});
  final String id;
  final Map cadeau;
  final int montant;
  @override
  State<_Remise> createState() => _RemiseState();
}

class _RemiseState extends State<_Remise> {
  late final _achat = TextEditingController(text: widget.montant == 0 ? '' : '${widget.montant}');
  Timer? _minuterie;
  bool _remis = false, _chargement = false, _libre = false;

  @override
  void initState() {
    super.initState();
    _minuterie = Timer.periodic(const Duration(seconds: 3), (_) => _suivre());
  }

  @override
  void dispose() {
    _minuterie?.cancel();
    _achat.dispose();
    super.dispose();
  }

  void _fin() {
    if (!mounted) return;
    _minuterie?.cancel();
    HapticFeedback.mediumImpact();
    setState(() => _remis = true);
  }

  Future<void> _suivre() async {
    if (_remis || _chargement || !auPremierPlan) return;
    _chargement = true;
    try {
      final r = await context.getInheritedWidgetOfExactType<Kado>()!.notifier!.api.appeler('GET', '/cashier/rewards/${widget.id}');
      if (r is! Map || r['status'] == 'RESERVED') return;
      if (r['status'] == 'USED') return _fin();
      _minuterie?.cancel();
      if (mounted) setState(() => _libre = true);
    } on ErreurKado catch (_) {
      // Le bouton reste là : la caisse peut confirmer elle-même.
    } finally {
      _chargement = false;
    }
  }

  /// La remise à faire sur ce montant, ou rien si le cadeau n'est pas un pourcentage.
  int? get _remise {
    final c = widget.cadeau, achat = int.tryParse(_achat.text) ?? 0;
    if (c['type'] != 'PERCENT_DISCOUNT' || c['value'] == null || achat == 0) return null;
    final calcul = achat * (c['value'] as num) ~/ 100, plafond = c['maxDiscountAmount'] as int?;
    return plafond == null ? calcul : min(calcul, plafond);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.cadeau, plafond = c['maxDiscountAmount'], remise = _remise;
    return Scaffold(
      appBar: AppBar(title: Titre(_remis ? 'Cadeau remis' : 'Cadeau à remettre')),
      body: ListView(padding: marges(context, cote: 20, haut: 20), children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [
          if (_remis) ...[
            _Bilan(phrase(c['label']), 'Ce cadeau est utilisé. Il ne peut plus servir.'),
            Bouton('Client suivant', action: () => Navigator.pop(context)),
          ] else if (_libre) ...[
            const _Bilan('Cadeau plus réservé', 'Les 10 minutes sont passées. Scannez de nouveau le code du client.', reussi: false),
            Bouton('Revenir à la caisse', action: () => Navigator.pop(context)),
          ] else ...[
            const Center(child: Noeud(Couleurs.surOrange, taille: 120)),
            Text(souder(phrase(c['label'])), textAlign: TextAlign.center, style: titre(28)),
            if (plafond != null) Text('Remise maximum : ${fcfa(plafond)}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (c['type'] == 'PERCENT_DISCOUNT') ...[
              MergeSemantics(child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [
                const Text('Montant de l’achat, en FCFA', style: TextStyle(fontWeight: FontWeight.w500)),
                TextField(
                  controller: _achat, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
                  onChanged: (_) => setState(() {}),
                ),
              ])),
              if (remise != null) Panneau(couleur: Couleurs.menthe, enfants: [
                Rangee(titre: 'Remise', fin: Text(fcfa(remise), style: titre(17))),
                Rangee(titre: 'À payer', fin: Text(fcfa(int.parse(_achat.text) - remise), style: titre(17, couleur: Couleurs.vert))),
              ]),
            ],
            const Text('Il est réservé pendant 10 minutes.', textAlign: TextAlign.center, style: TextStyle(color: Couleurs.gris)),
            Bouton('Cadeau remis au client', genre: Genre.accent, action: () async {
              await context.getInheritedWidgetOfExactType<Kado>()!.notifier!.api.appeler('POST', '/cashier/rewards/${widget.id}/deliver');
              _fin();
            }),
            Bouton('Pas maintenant', genre: Genre.second, action: () async {
              try {
                await context.getInheritedWidgetOfExactType<Kado>()!.notifier!.api.appeler('DELETE', '/cashier/rewards/${widget.id}'); // le client retrouve son cadeau tout de suite
              } on ErreurKado catch (_) {
                // Sans réseau, la réservation tombe seule au bout de 10 minutes.
              }
              if (context.mounted) Navigator.pop(context);
            }),
          ],
        ]),
      ]),
    );
  }
}

class _Touche extends StatelessWidget {
  const _Touche({required this.onTap, required this.child});
  final VoidCallback onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(color: Colors.white, borderRadius: BorderRadius.circular(12), child: InkWell(borderRadius: BorderRadius.circular(12), onTap: onTap, child: Center(child: child)));
}
