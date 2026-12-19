/// Jetons des QR, chiffrés puis signés par l'appareil. Format partagé : contrats/ticket-hors-ligne.json
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

String base64url(List<int> octets) => base64Url.encode(octets).replaceAll('=', '');
Uint8List octets(String b64) => base64Url.decode(base64Url.normalize(b64));

final _courbe = ECCurve_secp256r1();
final _hasard = Random.secure();
Uint8List auHasard(int n) => Uint8List.fromList(List.generate(n, (_) => _hasard.nextInt(256)));

Uint8List _surTrenteDeux(BigInt n) {
  final hexa = n.toRadixString(16).padLeft(64, '0');
  return Uint8List.fromList([for (var i = 0; i < 64; i += 2) int.parse(hexa.substring(i, i + 2), radix: 16)]);
}

BigInt _entier(List<int> o) => BigInt.parse(o.map((b) => b.toRadixString(16).padLeft(2, '0')).join(), radix: 16);

/// Identité d'un appareil autorisé. Rangée dans le coffre du téléphone, jamais ailleurs.
class Identite {
  const Identite({required this.id, required this.prive, required this.chiffre});
  factory Identite.lire(Map<String, dynamic> j) => Identite(id: j['id'], prive: j['prive'], chiffre: j['chiffre']);

  final String id, prive, chiffre;
  Map<String, dynamic> get json => {'id': id, 'prive': prive, 'chiffre': chiffre};
}

({String prive, String publique}) creerCles() {
  final tirage = FortunaRandom()..seed(KeyParameter(auHasard(32)));
  final paire = (ECKeyGenerator()..init(ParametersWithRandom(ECKeyGeneratorParameters(_courbe), tirage))).generateKeyPair();
  return (prive: base64url(_surTrenteDeux(paire.privateKey.d!)), publique: base64url(paire.publicKey.Q!.getEncoded(false)));
}

GCMBlockCipher _aes(bool chiffrer, Uint8List cle, Uint8List nonce, String type) =>
    GCMBlockCipher(AESEngine())..init(chiffrer, AEADParameters(KeyParameter(cle), 128, nonce, ascii.encode('KADO2|$type')));

/// [type] : O (vente de la caisse) ou C (code du client).
String sceller(String type, Map<String, dynamic> contenu, Identite appareil) {
  final json = jsonEncode(contenu);
  // Longueur arrondie : la taille du QR ne trahit pas le montant.
  final clair = utf8.encode(json.padRight((json.length / 32).ceil() * 32));
  final nonce = auHasard(12);
  final boite = _aes(true, octets(appareil.chiffre), nonce, type).process(clair);
  final corps = '${type}2.${base64url([...octets(appareil.id), ...nonce, ...boite])}';
  final signeur = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))
    ..init(true, PrivateKeyParameter(ECPrivateKey(_entier(octets(appareil.prive)), _courbe)));
  final s = signeur.generateSignature(utf8.encode('KADO|$corps')) as ECSignature;
  return '$corps.${base64url([..._surTrenteDeux(s.r), ..._surTrenteDeux(s.s)])}';
}

/// Ce que fait le serveur, pour les tests : signature d'abord, contenu ensuite. Rend null si le jeton est refusé.
Map<String, dynamic>? ouvrir(String jeton, {required String publique, required String chiffre}) {
  final [type, corps, signature] = jeton.split('.');
  final rs = octets(signature);
  final controle = ECDSASigner(SHA256Digest())
    ..init(false, PublicKeyParameter(ECPublicKey(_courbe.curve.decodePoint(octets(publique)), _courbe)));
  if (!controle.verifySignature(utf8.encode('KADO|$type.$corps'), ECSignature(_entier(rs.sublist(0, 32)), _entier(rs.sublist(32))))) return null;
  final boite = octets(corps).sublist(9);
  return jsonDecode(utf8.decode(_aes(false, octets(chiffre), boite.sublist(0, 12), type[0]).process(boite.sublist(12))));
}

final _forme = RegExp(r'^([TR]2\.[\w-]+|[OC]2\.[\w-]+\.[\w-]+)$');

/// Lit un QR : adresse « …/q#jeton » ou jeton seul. Ne vérifie rien : seul le serveur décide.
({String type, String jeton})? lireQr(String contenu) {
  final jeton = contenu.split('#').last.trim();
  return _forme.hasMatch(jeton) ? (type: jeton[0], jeton: jeton) : null;
}
