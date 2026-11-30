import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import '../models/alert.dart';
import '../models/feeding_meal.dart';
import '../models/tank.dart';

enum StaffRole { technician, manager, biologist }

class StaffMember {
  final String name;
  final String email;
  final StaffRole role;

  StaffMember({required this.name, required this.email, required this.role});

  bool get isOperator => role == StaffRole.technician;
  String get roleLabel => role.name.toUpperCase();
}

class HatcheryController extends ChangeNotifier {
  FirebaseAuth? _auth;
  FirebaseFirestore? _firestore;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _tanksSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _alertsSub;
  final Map<String, Map<String, dynamic>> _tankDataById = {};

  HatcheryController() {
    if (Firebase.apps.isNotEmpty) {
      _auth = FirebaseAuth.instance;
      _firestore = FirebaseFirestore.instance;
    }
  }

  StaffMember? currentUser;
  bool isConnected = false;
  bool isConnecting = false;
  String connectionStatusMessage = 'Déconnecté';
  String? initializationError;
  String? firestoreError;

  final List<Tank> tanks = [];
  Tank tank = Tank(id: 'n1', name: 'Bassin Nurserie N1');
  int currentFishCount = 0;
  double? waterTemperatureC;
  DateTime? waterTemperatureUpdatedAt;
  DateTime? lastFirestoreUpdateAt;
  String feederStatus = 'EN ATTENTE';
  String lastCommandAck = 'Aucune commande récente';
  final List<ReadingPoint> countHistory = [];
  final List<AlertItem> alerts = [];
  final Map<String, List<FeedingMeal>> _feedingPlans = {};

  int? _lastRecordedCount;

  Future<void> initialize() async {
    try {
      if (Firebase.apps.isEmpty) {
        throw StateError('Firebase.initializeApp() n’a pas réussi.');
      }
      _auth ??= FirebaseAuth.instance;
      _firestore ??= FirebaseFirestore.instance;
      if (!kIsWeb) {
        try {
          await GoogleSignIn.instance.initialize();
        } catch (error) {
          debugPrint('Google Sign-In non initialisé: $error');
        }
      }

      final user = _auth!.currentUser;
      if (user != null) currentUser = _staffMemberFor(user);
      initializationError = null;
    } catch (error) {
      initializationError = error.toString();
    }
    notifyListeners();

    if (currentUser != null) await startRealtimeSync();
  }

  StaffMember _staffMemberFor(User user) {
    final email = user.email ?? '';
    final normalizedEmail = email.toLowerCase();
    return StaffMember(
      name: user.displayName ?? email.split('@').first,
      email: email,
      role: normalizedEmail.contains('bio')
          ? StaffRole.biologist
          : StaffRole.technician,
    );
  }

  Future<bool> login(String email, String password) =>
      loginWithFirebase(email, password);

  Future<bool> loginWithFirebase(String email, String password) async {
    final auth = _auth;
    if (auth == null) {
      connectionStatusMessage = 'Firebase Auth non initialisé';
      notifyListeners();
      return false;
    }

    try {
      final credential = await auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw StateError('Firebase n’a retourné aucun utilisateur.');
      }
      currentUser = _staffMemberFor(user);
      notifyListeners();
      await startRealtimeSync();
      return true;
    } on FirebaseAuthException catch (error) {
      debugPrint('Erreur login Firebase (${error.code}): ${error.message}');
      return false;
    }
  }

  Future<bool> registerWithFirebase(
    String name,
    String email,
    String password,
  ) async {
    final auth = _auth;
    if (auth == null) {
      connectionStatusMessage = 'Firebase Auth non initialisé';
      notifyListeners();
      return false;
    }

    try {
      final credential = await auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw StateError('Firebase n’a retourné aucun utilisateur.');
      }
      final displayName = name.trim();
      if (displayName.isNotEmpty) await user.updateDisplayName(displayName);
      currentUser = StaffMember(
        name: displayName.isEmpty ? email.split('@').first : displayName,
        email: email.trim(),
        role: StaffRole.technician,
      );
      notifyListeners();
      await startRealtimeSync();
      return true;
    } on FirebaseAuthException catch (error) {
      debugPrint(
        'Erreur inscription Firebase (${error.code}): ${error.message}',
      );
      return false;
    }
  }

  Future<bool> sendPasswordResetEmail(String email) async {
    final auth = _auth;
    if (auth == null) return false;

    try {
      await auth.sendPasswordResetEmail(email: email.trim());
      return true;
    } on FirebaseAuthException catch (error) {
      debugPrint(
        'Erreur réinitialisation mot de passe Firebase (${error.code}): ${error.message}',
      );
      return false;
    }
  }

  Future<bool> signInWithGoogle() async {
    final auth = _auth;
    if (auth == null) {
      connectionStatusMessage = 'Firebase Auth non initialisé';
      notifyListeners();
      return false;
    }

    try {
      if (kIsWeb) {
        final credential = await auth.signInWithPopup(GoogleAuthProvider());
        final user = credential.user;
        if (user == null) {
          throw StateError('Firebase n’a retourné aucun utilisateur Google.');
        }
        currentUser = _staffMemberFor(user);
        notifyListeners();
        await startRealtimeSync();
        return true;
      }

      final googleUser = await GoogleSignIn.instance.authenticate();
      final idToken = googleUser.authentication.idToken;
      if (idToken == null) {
        throw StateError('Google n’a retourné aucun jeton d’identification.');
      }

      final credential = GoogleAuthProvider.credential(idToken: idToken);
      final userCredential = await auth.signInWithCredential(credential);
      final user = userCredential.user;
      if (user == null) {
        throw StateError('Firebase n’a retourné aucun utilisateur Google.');
      }

      currentUser = _staffMemberFor(user);
      notifyListeners();
      await startRealtimeSync();
      return true;
    } on FirebaseAuthException catch (error) {
      debugPrint(
        'Erreur connexion Google Firebase (${error.code}): ${error.message}',
      );
      return false;
    } on GoogleSignInException catch (error) {
      debugPrint('Connexion Google annulée ou impossible: $error');
      return false;
    } catch (error) {
      debugPrint('Erreur connexion Google: $error');
      return false;
    }
  }

  Future<void> logout() async {
    await stopRealtimeSync();
    if (!kIsWeb) await GoogleSignIn.instance.signOut();
    await _auth?.signOut();
    currentUser = null;
    isConnected = false;
    isConnecting = false;
    connectionStatusMessage = 'Déconnecté';
    notifyListeners();
  }

  Future<void> startRealtimeSync() async {
    await stopRealtimeSync();
    final firestore = _firestore;
    if (firestore == null || currentUser == null) {
      isConnected = false;
      connectionStatusMessage = firestore == null
          ? 'Firestore non initialisé'
          : 'Connectez-vous pour synchroniser Firestore';
      notifyListeners();
      return;
    }

    isConnecting = true;
    isConnected = false;
    firestoreError = null;
    connectionStatusMessage = 'Connexion à Firestore...';
    notifyListeners();

    try {
      final tanksRef = firestore.collection('tanks');
      final defaultTankRef = tanksRef.doc('n1');
      final defaultTank = await defaultTankRef.get();
      if (!defaultTank.exists) {
        await defaultTankRef.set({
          'name': 'Bassin Nurserie N1',
          'mode': 'AUTO (Vision)',
          'status': 'NOMINAL',
          'fish_count': 0,
          'feeder_status': 'EN ATTENTE',
          'last_command_ack': 'Aucune commande récente',
          'updated_at': FieldValue.serverTimestamp(),
        });
      }

      _tanksSub = tanksRef
          .snapshots(includeMetadataChanges: true)
          .listen(_handleTankSnapshot, onError: _handleFirestoreError);
      _alertsSub = firestore
          .collection('alerts')
          .orderBy('sent_at', descending: true)
          .snapshots(includeMetadataChanges: true)
          .listen(_handleAlertSnapshot, onError: _handleFirestoreError);
    } catch (error) {
      _handleFirestoreError(error);
    } finally {
      isConnecting = false;
      notifyListeners();
    }
  }

  void _handleTankSnapshot(QuerySnapshot<Map<String, dynamic>> snapshot) {
    _tankDataById
      ..clear()
      ..addEntries(snapshot.docs.map((doc) => MapEntry(doc.id, doc.data())));

    tanks
      ..clear()
      ..addAll(snapshot.docs.map(_tankFromDocument));

    if (tanks.isEmpty) {
      tank = Tank(id: 'n1', name: 'Bassin Nurserie N1');
      currentFishCount = 0;
      feederStatus = 'EN ATTENTE';
      lastCommandAck = 'Aucune commande récente';
      countHistory.clear();
      waterTemperatureC = null;
      waterTemperatureUpdatedAt = null;
      _feedingPlans.clear();
      _lastRecordedCount = null;
    } else {
      tank = tanks.firstWhere(
        (item) => item.id == tank.id,
        orElse: () => tanks.first,
      );
      _applySelectedTankData();
    }

    _updateConnectionState(snapshot.metadata.isFromCache);
    notifyListeners();
  }

  Tank _tankFromDocument(QueryDocumentSnapshot<Map<String, dynamic>> document) {
    final data = document.data();
    return Tank(
      id: document.id,
      name: data['name'] is String
          ? data['name'] as String
          : 'Bassin ${document.id}',
      mode: data['mode'] is String ? data['mode'] as String : 'AUTO (Vision)',
      status: data['status'] is String ? data['status'] as String : 'NOMINAL',
    );
  }

  void _applySelectedTankData() {
    currentFishCount = 0;
    waterTemperatureC = null;
    waterTemperatureUpdatedAt = null;
    feederStatus = 'EN ATTENTE';
    lastCommandAck = 'Aucune commande récente';
    lastFirestoreUpdateAt = null;
    _feedingPlans.clear();
    final data = _tankDataById[tank.id];
    if (data == null) return;

    final rawCount = data['fish_count'] ?? data['count'];
    if (rawCount is num) {
      currentFishCount = rawCount.round();
      if (_lastRecordedCount != currentFishCount) {
        countHistory.add(ReadingPoint(DateTime.now(), currentFishCount));
        if (countHistory.length > 30) countHistory.removeAt(0);
        _lastRecordedCount = currentFishCount;
      }
    }
    if (data['feeder_status'] is String) {
      feederStatus = data['feeder_status'] as String;
    }
    if (data['last_command_ack'] is String) {
      lastCommandAck = data['last_command_ack'] as String;
    }
    final rawTemperature = data['water_temperature'];
    if (rawTemperature is num && rawTemperature.isFinite) {
      waterTemperatureC = rawTemperature.toDouble();
      waterTemperatureUpdatedAt = _dateFromFirestore(
        data['water_temperature_updated_at'],
      );
    }
    if (data['status'] is String) tank.status = data['status'] as String;
    lastFirestoreUpdateAt =
        _dateFromFirestore(data['updated_at'] ?? data['last_updated']) ??
        DateTime.now();
    _loadFeedingPlans(data['feeding_plans']);
  }

  void _loadFeedingPlans(Object? rawPlans) {
    _feedingPlans.clear();
    if (rawPlans is! Map) return;

    for (final entry in rawPlans.entries) {
      if (entry.key is! String || entry.value is! List) continue;
      final meals = <FeedingMeal>[];
      for (final rawMeal in entry.value as List) {
        if (rawMeal is Map && rawMeal['time'] is String) {
          meals.add(
            FeedingMeal(
              time: rawMeal['time'] as String,
              cancelled: rawMeal['cancelled'] == true,
            ),
          );
        }
      }
      _feedingPlans[entry.key as String] = meals;
    }
  }

  List<FeedingMeal> feedingPlanFor(DateTime date) {
    final meals = List<FeedingMeal>.of(
      _feedingPlans[_feedingPlanDateKey(date)] ?? FeedingMeal.defaults,
    )..sort((a, b) => a.time.compareTo(b.time));
    return List.unmodifiable(meals);
  }

  Future<void> saveFeedingPlan(DateTime date, List<FeedingMeal> meals) async {
    final timePattern = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
    if (meals.any((meal) => !timePattern.hasMatch(meal.time))) {
      throw ArgumentError('Meal times must use the 24-hour HH:mm format.');
    }

    final dateKey = _feedingPlanDateKey(date);
    final serializedMeals = meals
        .map((meal) => {'time': meal.time, 'cancelled': meal.cancelled})
        .toList();
    await _requireFirestore().collection('tanks').doc(tank.id).set({
      'feeding_plans': {dateKey: serializedMeals},
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    _feedingPlans[dateKey] = List.of(meals);
    notifyListeners();
  }

  String _feedingPlanDateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  void _handleAlertSnapshot(QuerySnapshot<Map<String, dynamic>> snapshot) {
    alerts
      ..clear()
      ..addAll(snapshot.docs.map(_alertFromDocument));
    _updateConnectionState(snapshot.metadata.isFromCache);
    notifyListeners();
  }

  AlertItem _alertFromDocument(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();
    return AlertItem(
        id: document.id,
        level: data['level'] is String ? data['level'] as String : 'WARNING',
        message: data['message'] is String ? data['message'] as String : '',
        sentAt: _dateFromFirestore(data['sent_at']) ?? DateTime.now(),
      )
      ..acknowledgedAt = _dateFromFirestore(data['acknowledged_at'])
      ..acknowledgedBy = data['acknowledged_by'] as String?
      ..realCause = data['real_cause'] as String?;
  }

  DateTime? _dateFromFirestore(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  void _updateConnectionState(bool fromCache) {
    isConnected = !fromCache;
    if (isConnected) firestoreError = null;
    connectionStatusMessage = fromCache
        ? 'Firestore hors ligne — données en cache'
        : 'Connecté à Firebase Cloud Firestore';
  }

  void _handleFirestoreError(Object error) {
    firestoreError = error.toString();
    isConnected = false;
    connectionStatusMessage = 'Erreur Firestore: $error';
    debugPrint('Erreur Firestore: $error');
    notifyListeners();
  }

  Future<void> stopRealtimeSync() async {
    await _tanksSub?.cancel();
    await _alertsSub?.cancel();
    _tanksSub = null;
    _alertsSub = null;
  }

  void selectTank(String id) {
    tank = tanks.firstWhere((item) => item.id == id);
    countHistory.clear();
    _lastRecordedCount = null;
    _applySelectedTankData();
    notifyListeners();
  }

  Future<void> createTank(String name, String mode) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) throw ArgumentError('Tank name is required.');
    final firestore = _requireFirestore();
    final id = 'tank-${DateTime.now().microsecondsSinceEpoch}';
    await firestore.collection('tanks').doc(id).set({
      'name': trimmedName,
      'mode': mode.trim().isEmpty ? 'AUTO (Vision)' : mode.trim(),
      'status': 'NOMINAL',
      'fish_count': 0,
      'feeder_status': 'EN ATTENTE',
      'last_command_ack': 'Aucune commande récente',
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateTank(Tank updatedTank, String name, String mode) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) throw ArgumentError('Tank name is required.');
    await _requireFirestore().collection('tanks').doc(updatedTank.id).set({
      'name': trimmedName,
      'mode': mode.trim().isEmpty ? 'AUTO (Vision)' : mode.trim(),
      'status': updatedTank.status,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> deleteTank(Tank tankToDelete) async {
    if (tanks.length <= 1) {
      throw StateError('At least one tank must remain.');
    }
    await _requireFirestore().collection('tanks').doc(tankToDelete.id).delete();
  }

  FirebaseFirestore _requireFirestore() {
    final firestore = _firestore;
    if (firestore == null) {
      throw StateError('Firestore is not initialized.');
    }
    if (currentUser == null) {
      throw StateError('Sign in before using Firestore.');
    }
    return firestore;
  }

  Future<void> createAlert({
    required String level,
    required String message,
  }) async {
    final trimmedMessage = message.trim();
    if (trimmedMessage.isEmpty) {
      throw ArgumentError('Alert message is required.');
    }
    final firestore = _requireFirestore();
    final alertId = 'ALT-${DateTime.now().microsecondsSinceEpoch}';
    final batch = firestore.batch();
    batch.set(firestore.collection('alerts').doc(alertId), {
      'level': level,
      'message': trimmedMessage,
      'sent_at': FieldValue.serverTimestamp(),
      'acknowledged_at': null,
      'acknowledged_by': null,
      'real_cause': null,
    });
    batch.set(firestore.collection('tanks').doc(tank.id), {
      'status': 'WARNING',
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await batch.commit();
  }

  Future<void> deleteAlert(AlertItem alert) async {
    await _requireFirestore().collection('alerts').doc(alert.id).delete();
  }

  Future<void> acknowledgeAlert(AlertItem alert) async {
    final user = currentUser;
    if (user == null) throw StateError('Sign in before acknowledging alerts.');

    await _requireFirestore().collection('alerts').doc(alert.id).update({
      'acknowledged_at': FieldValue.serverTimestamp(),
      'acknowledged_by': user.name,
    });

    final allAcknowledged = alerts.every(
      (item) => item.id == alert.id || item.isAcknowledged,
    );
    if (allAcknowledged) {
      await _requireFirestore().collection('tanks').doc(tank.id).set({
        'status': 'NOMINAL',
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
  }

  Future<void> simulateAlert() => createAlert(
    level: 'CRITICAL',
    message: 'Sursaturation détectée : arrêt d\'urgence vision',
  );

  Future<void> recordIncidentCause(AlertItem alert, String cause) async {
    await _requireFirestore().collection('alerts').doc(alert.id).update({
      'real_cause': cause,
    });
  }

  Future<void> sendActuatorCommand(String actuator, String action) async {
    final user = currentUser;
    if (user == null || !user.isOperator) {
      throw StateError('Only a technician can send actuator commands.');
    }

    await _requireFirestore().collection('tanks').doc(tank.id).set({
      'command': {
        'actuator': actuator,
        'cmd': action,
        'operator': user.email,
        'updated_at': FieldValue.serverTimestamp(),
      },
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    lastCommandAck = 'Commande $action envoyée à $actuator';
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(stopRealtimeSync());
    super.dispose();
  }
}
