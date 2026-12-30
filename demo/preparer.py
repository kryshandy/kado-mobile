"""Fabrique la version de démonstration : une copie de l'application, reliée à un faux serveur, sans accès à Internet.

python demo/preparer.py ../kado-demo
"""
import pathlib
import shutil
import sys

MOBILE = pathlib.Path(__file__).resolve().parent.parent
ICI = pathlib.Path(sys.argv[1]).resolve()
assert not ICI.exists(), f'{ICI} existe déjà : choisissez un nouveau dossier'
assert MOBILE not in ICI.parents, 'la copie doit être hors du projet'

# La clé de la vraie application ne doit jamais signer la démonstration.
shutil.copytree(MOBILE, ICI, ignore=shutil.ignore_patterns('.git', '.github', '.dart_tool', '.gradle', '.idea', 'build', 'symboles', 'key.properties', '*.jks', '*.keystore', 'local.properties'))
shutil.copytree(ICI / 'demo/lib', ICI / 'lib/demo')
shutil.copy(ICI / 'demo/test/demo_test.dart', ICI / 'test')
shutil.rmtree(ICI / 'demo')


def changer(chemin, *paires):
    """Remplace chaque texte, présent une seule fois. Sinon l'application a changé : on s'arrête au lieu de livrer une démonstration incomplète."""
    f = ICI / chemin
    texte = f.read_text(encoding='utf-8')
    for avant, apres in paires:
        assert texte.count(avant) == 1, (chemin, avant)
        texte = texte.replace(avant, apres)
    f.write_text(texte, encoding='utf-8', newline='\n')


changer('lib/main.dart',
        ("import 'ecrans/caisse.dart';", "import 'demo/bandeau.dart';\nimport 'demo/serveur.dart';\nimport 'ecrans/caisse.dart';"),
        ("  runApp(Application(session: Session(Api(Coffre()), Systeme())..demarrer()));",
         "  final coffre = Coffre();\n  final serveur = ServeurDemo(coffre);\n"
         "  final session = Session(Api(coffre, client: serveur, adresse: 'https://demo.invalid'), Systeme());\n"
         "  serveur.surCode = (attendu) => codeAttendu.value = attendu;\n  runApp(Application(session: session..demarrer()));"),
        ("          title: 'Kado',", "          title: 'Kado Démo',"),
        ("clamp(1, 2), child: page!)", "clamp(1, 2), child: Bandeau(pages: _pages, child: page!))"))

changer('lib/interface/scanner.dart',
        ("import '../coeur/jetons.dart';", "import '../coeur/jetons.dart';\nimport '../demo/bandeau.dart';"),
        ("Column(spacing: 14, children: [\n", "Column(spacing: 14, children: [\n        SansCamera(types: widget.types, lu: (j) {\n          if (_fini) return;\n          _fini = true;\n          widget.lu(j);\n        }),\n"))

changer('lib/coeur/systeme.dart',
        ("  /// Remplace toutes les zones surveillées.",
         "  /// Démonstration : le même rappel que dans la vraie version, tout de suite.\n"
         "  Future<void> montrerDemo() => _notifications.show(\n"
         "        id: 999, title: 'Un cadeau vous attend', body: 'Un jus de 1 litre offert chez Jus Baobab.', notificationDetails: _rappels,\n"
         "        payload: jsonEncode({'kind': 'REMINDER_OPENED', 'path': '/app/cadeaux', 'merchantId': 'baobab'}),\n      );\n\n"
         "  /// Remplace toutes les zones surveillées."))

with (ICI / 'lib/coeur/jetons.dart').open('a', encoding='utf-8', newline='\n') as s:
    s.write('''
/// Démonstration : lit un jeton venu d'un autre téléphone. La signature n'est pas contrôlée, car aucun serveur ne connaît les deux appareils.
({String appareil, Map contenu}) descellerDemo(String jeton, String chiffre) {
  final [type, corps, _] = jeton.split('.');
  final o = octets(corps);
  return (appareil: base64url(o.sublist(0, 9)), contenu: jsonDecode(utf8.decode(_aes(false, octets(chiffre), o.sublist(9, 21), type[0]).process(o.sublist(21)))));
}
''')

# S'installe à côté de la vraie application. Aucun accès à Internet : le téléphone lui-même l'interdit.
changer('android/app/build.gradle.kts', ('applicationId = "cm.ngafrica.kado"', 'applicationId = "cm.ngafrica.kado.demo.refonte"'))
changer('android/app/src/main/AndroidManifest.xml',
        ('<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n    <uses-permission android:name="android.permission.INTERNET"/>',
         '<manifest xmlns:android="http://schemas.android.com/apk/res/android" xmlns:tools="http://schemas.android.com/tools">\n'
         '    <uses-permission android:name="android.permission.INTERNET" tools:node="remove"/>'),
        ('android:label="Kado"', 'android:label="Kado Démo"'))
# La vraie version interdit les captures et la projection de l'écran. Une démonstration doit pouvoir être projetée.
changer('android/app/src/main/kotlin/cm/ngafrica/kado/MainActivity.kt',
        ('        window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)\n',
         '        // Démonstration : captures et projection permises.\n'),
        ('        // Pas de capture d\'écran des codes, et rien de visible dans la liste des applications récentes.\n', ''),
        ('import android.view.WindowManager\n', ''))
print(f'Démonstration prête dans {ICI}')
