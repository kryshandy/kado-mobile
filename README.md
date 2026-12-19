# Kado mobile

Application Flutter des clients et des caissiers. Un employé arrive sur la caisse, un client sur ses cartes.

- `lib/coeur` : chiffrement des QR, coffre du téléphone, appels au serveur, ventes et tickets sans réseau.
- `lib/interface` : marque et éléments communs.
- `lib/ecrans` : connexion, client, profil, caisse.

Gérer les règles, l'équipe et l'administration se fait sur le site.

Installation et publication : [docs/mise-en-service.md](../docs/mise-en-service.md)

## Rester synchronisé

Les échanges entre les trois projets sont décrits dans [contrats/README.md](contrats/README.md). Les tests échouent dès qu’une route, un code ou une réponse ne correspond plus.
