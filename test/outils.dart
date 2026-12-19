import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:kado/coeur/coffre.dart';

/// Coffre en mémoire : passe par le JSON, comme le vrai.
class CoffreMemoire extends Coffre {
  final boite = <String, String>{};
  @override
  Future<dynamic> lire(String cle) async => boite[cle] == null ? null : jsonDecode(boite[cle]!);
  @override
  Future<void> ecrire(String cle, Object? valeur) async => boite[cle] = jsonEncode(valeur);
  @override
  Future<void> retirer(String cle) async => boite.remove(cle);
  @override
  Future<void> retirerDebut(String debut) async => boite.removeWhere((c, _) => c.startsWith(debut));
}

http.Response reponse(Object corps, [int etat = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(corps)), etat, headers: {'content-type': 'application/json'});
