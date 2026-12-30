# Kado mobile

Application Android et iPhone pour les clients et la caisse. Un employé arrive sur la caisse, un client sur ses cartes. Les règles, l'équipe et l'administration se gèrent sur le site.

Flutter 3.44, Dart 3.12. Les autres projets : [kado-backend](https://github.com/kryshandy/kado-backend) et [kado-web](https://github.com/kryshandy/kado-web).

## Installer

Il faut Flutter, et [kado-backend](https://github.com/kryshandy/kado-backend) lancé sur le port 8000.

```powershell
flutter pub get
```

Avec un émulateur Android ouvert :

```powershell
flutter run
```

Sur un vrai téléphone, donnez l'adresse de l'ordinateur sur le même Wi-Fi, et ajoutez-la dans `ALLOWED_HOSTS` du serveur :

```powershell
flutter run --dart-define=KADO_API=http://192.168.1.20:8000
```

Sans `KADO_API`, l'application cherche `http://10.0.2.2:8000`, l'adresse de votre ordinateur vue par l'émulateur. Une version publiée refuse une adresse sans `https`.

## Où se trouve quoi

| Fichier | Contenu |
|---|---|
| `lib/main.dart` | Démarrage, choix entre caisse et cartes, envoi toutes les 30 secondes |
| `lib/coeur/api.dart` | Appels au serveur, renouvellement de session |
| `lib/coeur/coffre.dart` | Coffre du téléphone (Keystore, trousseau) |
| `lib/coeur/jetons.dart` | Chiffrement et signature des QR |
| `lib/coeur/horsligne.dart` | Ventes et tickets gardés sans réseau |
| `lib/coeur/session.dart` | Utilisateur connecté et synchronisation |
| `lib/coeur/rappels.dart` | Quels rappels, quand, et quelles alertes de passage. Calcul pur, identique au serveur |
| `lib/coeur/systeme.dart` | Notifications, alarmes, zones surveillées et position |
| `lib/coeur/veille.dart` | Reprogramme tout à chaque ouverture, garde et envoie l'activité |
| `lib/interface` | Marque, scanner, éléments communs |
| `lib/ecrans` | Connexion, client, rappels, profil, caisse |
| `contrats` | Copie de ce que promet le serveur. Ne pas modifier ici |

## Règles à ne jamais casser

1. **Aucun secret du serveur dans l'application.** Tout le monde peut l'ouvrir et l'étudier.
2. **Ne jamais afficher un point que le serveur n'a pas confirmé.**
3. **Les clés de l'appareil restent dans le coffre du téléphone**, jamais dans un fichier ni dans une sauvegarde.
4. **Un bouton se bloque pendant l'envoi.** Utilisez `Bouton`, pas un bouton brut.
5. **Tout écran doit tenir sur 320 points de large avec un texte agrandi une fois et demie.** Les tests le vérifient.
6. **La position du client ne quitte jamais le téléphone.** Elle n'apparaît dans aucun appel au serveur.
7. **Expliquer avant de demander la position.** Le Play Store l'exige.

## Rappels et passages

Le téléphone programme lui-même ses dix prochains rappels. Ils arrivent dans sa zone de notifications, application fermée et sans réseau. Les zones autour des magasins sont confiées à Android ou à iOS, sans GPS permanent.

Pour essayer un passage dans l'émulateur : autorisez « Toujours » la position, activez la précision de la localisation dans les réglages d'Android, puis « Me prévenir près d'une boutique » et déplacez-vous avec « Extended controls », « Location ». Android peut mettre quelques minutes à réagir.

## Tester

```powershell
flutter analyze
```

```powershell
flutter test
```

Les tests affichent les écrans avec de vraies réponses du serveur, enregistrées dans `contrats/reponses.json`.

## Rester synchronisé avec le serveur

Le dossier `contrats` est copié depuis le backend par `python manage.py contrats`. Si un test de contrat échoue, le serveur a changé : adaptez l'application, pas le contrat. Marche complète : [contrats/README.md](contrats/README.md).

Une application installée n'est pas mise à jour le jour même. Le serveur doit donc garder les anciennes routes tant que d'anciennes versions circulent.

## Publier sur Android

Créez la clé de signature, gardez-en une copie hors de l'ordinateur, puis écrivez `android/key.properties` avec `storeFile`, `storePassword`, `keyAlias` et `keyPassword`. Ce fichier n'entre jamais dans Git.

Augmentez `version` dans `pubspec.yaml`, puis :

```powershell
flutter build appbundle --release --obfuscate --split-debug-info=symboles --dart-define=KADO_API=https://votre-adresse
```

Gardez le dossier `symboles` de chaque version : il sert à lire les rapports d'erreur.

Avant l'envoi, remplissez la déclaration de position en arrière-plan dans la Play Console : l'alerte de passage en a besoin.

L'iPhone demande un Mac avec Xcode, ou un service de construction en ligne, et un compte développeur Apple.

## Commits

Une phrase qui commence par un verbe au présent : « Ajoute… », « Corrige… », « Documente… ». Un sujet par commit.

## Publication automatique

À chaque nouvelle version de `main`, GitHub lance les tests puis publie une release avec deux APK (`.github/workflows/publier.yml`). Un test en échec bloque la publication. Ces adresses donnent toujours la dernière version :

- reliée au serveur : https://github.com/kryshandy/kado-mobile/releases/latest/download/Kado.apk
- démonstration sans réseau : https://github.com/kryshandy/kado-mobile/releases/latest/download/Kado-Demo.apk

Si le serveur change ses contrats, poussez `backend` avant `mobile` : les tests comparent les deux.

### Clés de signature

Android n'installe une mise à jour que si elle est signée avec la même clé. Les clés se posent dans GitHub : Settings, Secrets and variables, Actions, New repository secret.

| Secret | Contenu |
|---|---|
| `CLE_KADO` | Le fichier `.jks` de l'application, converti en base64 |
| `CLE_KADO_PROPRIETES` | Le contenu de `android/key.properties` |
| `CLE_DEMO` | Le fichier `.jks` de la démonstration, converti en base64 |
| `CLE_DEMO_PROPRIETES` | Le contenu du `key.properties` de la démonstration |

Pour copier un fichier `.jks` en base64, dans PowerShell :

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("chemin\vers\cle.jks")) | Set-Clipboard
```

Sans ces secrets, l'APK porte une clé d'essai, différente à chaque version : il faut désinstaller l'ancienne avant d'installer la nouvelle. La release le signale.
