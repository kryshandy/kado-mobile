# Kado Démo : guide de présentation

`Kado-Demo.apk` est une version de démonstration pour téléphone Android. Elle marche sans Internet et sans le serveur Django. Les personnes, les boutiques et les achats sont inventés.

Elle s'installe à côté de la vraie application, sous le nom « Kado Démo ». Les deux ne se mélangent pas.

## Installer

1. Envoyez `Kado-Demo.apk` sur le téléphone (câble, Bluetooth, WhatsApp ou Google Drive).
2. Touchez le fichier. Android demande l'autorisation d'installer depuis cette source : acceptez-la.
3. Play Protect peut afficher un avertissement, car l'application ne vient pas du Play Store.
4. Ouvrez « Kado Démo ».

## Le bandeau en haut de l'écran

Touchez-le à tout moment. Il permet de :

- changer de personne sans taper de numéro ;
- couper le réseau, pour montrer ce que Kado fait pendant une coupure (le mode avion n'a aucun effet sur cette version) ;
- montrer un rappel dans la zone de notifications, 5 secondes plus tard ;
- tout remettre à zéro avant la présentation suivante.

## Les comptes

Le code est toujours **123456** : il s'affiche dans le bandeau. Aucun SMS ne part.

| Personne | Numéro | Ce qu'elle montre |
|---|---|---|
| Awa, cliente | 600 00 00 01 | 4 cartes, 2 cadeaux, un historique d'achats, et 5 boutiques à découvrir |
| Marie, caissière | 600 00 00 02 | La caisse de Marché Horizon |
| Serge, gérant | 600 00 00 03 | Deux commerces, et l'autorisation d'une caisse sans réseau |
| Nouveau client | tout autre numéro à 9 chiffres qui commence par 6 | L'inscription, sans aucune carte |

## Parcours conseillé, avec un seul téléphone

Au-dessus de chaque appareil photo, le bouton « Démo : scanner sans appareil photo » remplace le deuxième téléphone.

1. **S'inscrire.** Tapez un numéro quelconque, puis 123456. Ouvrez « Découvrir » : toutes les boutiques qui utilisent Kado y sont, sur le plan et dans la liste. Touchez une boutique, puis « Ajouter la carte ».
2. **Gagner un cadeau.** Bandeau, « Awa ». Scanner, « Salon Élégance » : le 5e tampon débloque une coiffure offerte.
3. **Utiliser le cadeau.** Ouvrez-le, « Utiliser maintenant ». Après 20 secondes, la démonstration fait comme si la caisse avait scanné. Touchez « J'ai reçu mon cadeau ».
4. **Choisir ce que la boutique sait.** Profil, « Ce que je partage ».
5. **Encaisser.** Bandeau, « Marie ». Tapez un montant, « Afficher le code ». Après 20 secondes, la démonstration fait comme si Awa avait scanné : « Achat compté » apparaît seul sur la caisse. Awa a vraiment reçu son point.
6. **Remettre un cadeau.** Avec Marie, « Remettre un cadeau », « 30 % de réduction ».
7. **Passer une coupure, côté client.** Avec Awa, coupez le réseau et scannez : « Ticket gardé, pas encore compté ». Rétablissez le réseau : les points arrivent seuls.
8. **Passer une coupure, côté caisse.** Avec Serge, « Travailler sans réseau », « Autoriser ». Coupez le réseau et encaissez : la vente est gardée. Rétablissez : elle part seule.
9. **Recevoir un rappel.** Bandeau, « Montrer un rappel dans 5 secondes », puis revenez à l'écran d'accueil du téléphone.

## Avec deux téléphones

Installez l'APK sur les deux. Entrez comme Marie sur le premier, et comme Awa ou un nouveau client sur le second. Marie affiche le code, le client le scanne avec l'appareil photo : les points s'ajoutent sur le téléphone du client.

Les deux téléphones n'ont pas de serveur commun. Si c'est la caisse qui scanne le client, les points s'affichent donc sur la caisse, pas sur le téléphone du client. Dans la vraie version, les deux se mettent à jour.

## Ce que cette version ne montre pas

- Le site des commerçants et l'administration : ils sont sur le web, pas dans l'application mobile.
- L'envoi réel des SMS.
- Le contrôle des signatures et la lutte contre la fraude, qui se font sur le serveur.
- L'alerte « à côté d'une boutique » demande d'être vraiment à moins de 200 mètres de l'adresse inventée, à Yaoundé.

Les captures et la projection de l'écran sont permises ici. Elles sont interdites dans la vraie application.

## Pour la personne qui développe

- `preparer.py` copie l'application et la relie au faux serveur, `lib/serveur.dart`. Ne modifiez pas la copie : changez l'application ou ce dossier.
- GitHub fabrique et publie `Kado-Demo.apk` à chaque nouvelle version de `main` (`.github/workflows/publier.yml`).

Pour l'essayer sur votre ordinateur, depuis `mobile` :

```
python demo/preparer.py ../kado-demo
cd ../kado-demo
flutter run
```
