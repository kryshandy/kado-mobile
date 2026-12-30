/// Tout ce que Kado demande au téléphone : notifications, alarmes et zones autour des boutiques.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:native_geofence/native_geofence.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'coffre.dart';
import 'rappels.dart';

/// Ce que le client a autorisé dans son téléphone. position : même application fermée. precise : Android sait surveiller une zone.
typedef Permis = ({bool notifications, bool heureExacte, bool position, bool precise});
typedef Zone = ({String id, double latitude, double longitude});
typedef Point = ({double latitude, double longitude});

const cleCartes = 'veille|cartes', clePassages = 'veille|passages';
const _natif = MethodChannel('kado/position');
const _rayon = 200.0; // mètres. En dessous, les téléphones ratent souvent l'entrée.

NotificationDetails _style(String id, String nom, String description) => NotificationDetails(
      android: AndroidNotificationDetails(
        id, nom,
        channelDescription: description,
        icon: 'ic_rappel',
        color: const Color(0xFF016146),
        visibility: NotificationVisibility.private, // écran verrouillé : contenu masqué, selon le réglage du téléphone
        category: AndroidNotificationCategory.reminder,
        styleInformation: const BigTextStyleInformation(''),
      ),
      iOS: const DarwinNotificationDetails(),
    );
final _rappels = _style('rappels', 'Rappels', 'Cadeaux, et cadeaux qui expirent');
final _passages = _style('passages', 'À côté d’une boutique', 'Quand vous passez près d’une boutique de vos cartes');

Future<FlutterLocalNotificationsPlugin> _ouvrir([void Function(Map)? touche]) async {
  final notifications = FlutterLocalNotificationsPlugin();
  void lu(NotificationResponse? r) {
    if (r?.payload != null) touche?.call(jsonDecode(r!.payload!));
  }

  await notifications.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('ic_rappel'),
      iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
    ),
    onDidReceiveNotificationResponse: lu,
  );
  if (touche != null) {
    final depart = await notifications.getNotificationAppLaunchDetails();
    if (depart?.didNotificationLaunchApp == true) lu(depart!.notificationResponse);
  }
  return notifications;
}

/// Réveillé par le téléphone à l'entrée d'une zone, application fermée comprise. Aucun réseau, aucune position envoyée.
@pragma('vm:entry-point')
Future<void> passageACote(GeofenceCallbackParams entree) async {
  final coffre = Coffre();
  final cartes = await coffre.lire(cleCartes) as List? ?? const [];
  final passes = await coffre.lire(clePassages) as List? ?? const [];
  final maintenant = DateTime.now();
  for (final zone in entree.geofences) {
    final carte = cartes.where((c) => (c['stores'] as List).any((s) => s['id'] == zone.id)).firstOrNull;
    final alerte = carte == null ? null : alertePassage(carte, passes, maintenant);
    if (alerte == null) continue;
    final String boutique = carte['merchant']['id'];
    await (await _ouvrir()).show(
      id: 1000 + boutique.hashCode % 1000,
      title: alerte.title,
      body: alerte.body,
      notificationDetails: _passages,
      payload: jsonEncode({'kind': 'NEARBY_OPENED', 'path': '/app/cartes/$boutique', 'merchantId': boutique}),
    );
    final recents = passes.where((p) => maintenant.difference(DateTime.parse(p['at'])) < const Duration(days: 30));
    await coffre.ecrire(clePassages, [...recents, {'merchantId': boutique, 'at': maintenant.toUtc().toIso8601String()}]);
    return; // une alerte à la fois, même dans un marché où plusieurs zones se touchent
  }
}

class Systeme {
  late final FlutterLocalNotificationsPlugin _notifications;
  AndroidFlutterLocalNotificationsPlugin? get _android => _notifications.resolvePlatformSpecificImplementation();
  IOSFlutterLocalNotificationsPlugin? get _ios => _notifications.resolvePlatformSpecificImplementation();

  /// [touche] reçoit ce que porte la notification touchée, y compris celle qui vient d'ouvrir l'application.
  Future<void> preparer(void Function(Map) touche) async {
    _notifications = await _ouvrir(touche);
    await NativeGeofenceManager.instance.initialize();
  }

  Future<Permis> permis() async => (
        notifications: await _android?.areNotificationsEnabled() ?? (await _ios?.checkPermissions())?.isEnabled ?? false,
        heureExacte: await _android?.canScheduleExactNotifications() ?? true,
        position: await Geolocator.checkPermission() == LocationPermission.always,
        precise: !Platform.isAndroid || await _natif.invokeMethod('precise') == true,
      );

  Future<bool> autoriserNotifications() async =>
      await _android?.requestNotificationsPermission() ?? await _ios?.requestPermissions(alert: true, badge: true, sound: true) ?? false;
  Future<void> autoriserHeureExacte() async => _android?.requestExactAlarmsPermission();
  Future<void> ouvrirReglages() => Geolocator.openAppSettings();
  Future<void> ouvrirLocalisation() => Geolocator.openLocationSettings();

  /// Le téléphone accorde d'abord « pendant l'utilisation », puis « toujours » : deux demandes, dans cet ordre.
  Future<bool> autoriserPosition() async {
    await _autoriserSurPlace();
    if (await Geolocator.checkPermission() == LocationPermission.whileInUse) {
      if (Platform.isAndroid) {
        await _natif.invokeMethod('toujours');
      } else {
        await Geolocator.requestPermission();
      }
    }
    return await Geolocator.checkPermission() == LocationPermission.always;
  }

  Future<void> _autoriserSurPlace() async {
    if (!await Geolocator.isLocationServiceEnabled()) throw const ErreurKado('POSITION', 'Activez la localisation du téléphone, puis réessayez.');
    var etat = await Geolocator.checkPermission();
    if (etat == LocationPermission.denied) etat = await Geolocator.requestPermission();
    if (etat == LocationPermission.denied || etat == LocationPermission.deniedForever) {
      throw const ErreurKado('POSITION', 'Autorisez la position pour Kado dans les réglages du téléphone.');
    }
  }

  Future<Point> position() async {
    try {
      await _autoriserSurPlace();
      final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 20)));
      return (latitude: p.latitude, longitude: p.longitude);
    } on ErreurKado {
      rethrow;
    } on Exception {
      throw const ErreurKado('POSITION', 'Position introuvable. Réessayez dehors.');
    }
  }

  /// Dernière position connue du téléphone. N'allume rien et ne demande rien.
  Future<Point?> dernierePosition() async {
    final p = await Geolocator.getLastKnownPosition();
    return p == null ? null : (latitude: p.latitude, longitude: p.longitude);
  }

  /// Remplace tous les rappels à venir. Le téléphone les montrera lui-même, application fermée et sans réseau.
  Future<void> programmer(List<Rappel> rappels) async {
    await _notifications.cancelAllPendingNotifications();
    final exact = await _android?.canScheduleExactNotifications() ?? true;
    for (final (i, r) in rappels.indexed) {
      await _notifications.zonedSchedule(
        id: i + 1,
        title: r.title,
        body: r.body,
        notificationDetails: _rappels,
        scheduledDate: tz.TZDateTime.from(r.at, tz.UTC),
        androidScheduleMode: exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
        payload: jsonEncode({'kind': 'REMINDER_OPENED', 'path': r.path, 'merchantId': r.merchantId}),
      );
    }
  }

  /// Remplace toutes les zones surveillées. Refait à chaque ouverture : Android les oublie quand la localisation est coupée.
  Future<void> surveiller(List<Zone> zones) async {
    await NativeGeofenceManager.instance.removeAllGeofences();
    for (final z in zones) {
      await NativeGeofenceManager.instance.createGeofence(
        Geofence(
          id: z.id,
          location: Location(latitude: z.latitude, longitude: z.longitude),
          radiusMeters: _rayon,
          triggers: const {GeofenceEvent.enter},
          iosSettings: const IosGeofenceSettings(),
          androidSettings: const AndroidGeofenceSettings(initialTriggers: {}, notificationResponsiveness: Duration(minutes: 1)),
        ),
        passageACote,
      );
    }
  }

  /// Déconnexion : plus rien du compte précédent ne doit s'afficher.
  Future<void> toutArreter() async {
    await _notifications.cancelAll();
    await NativeGeofenceManager.instance.removeAllGeofences();
  }

  /// Android lève une erreur quand aucune application ne convient, iOS répond faux.
  Future<bool> _versDehors(Uri adresse) async {
    try {
      return await launchUrl(adresse, mode: LaunchMode.externalApplication);
    } on PlatformException {
      return false;
    }
  }

  Future<void> appeler(String numero) async {
    if (!await _versDehors(Uri(scheme: 'tel', path: numero))) throw const ErreurKado('POSITION', 'Ce téléphone ne peut pas appeler.');
  }

  Future<void> itineraire(num latitude, num longitude) async {
    final adresse = Platform.isIOS ? 'https://maps.apple.com/?daddr=$latitude,$longitude' : 'https://www.google.com/maps/dir/?api=1&destination=$latitude,$longitude';
    if (!await _versDehors(Uri.parse(adresse))) throw const ErreurKado('POSITION', 'Aucune application de carte sur ce téléphone.');
  }
}
