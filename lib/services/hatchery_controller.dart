import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import '../models/alert.dart';
import '../models/feeding_meal.dart';
import '../models/tank.dart';
import 'alert_notification_service.dart';

const _inviteAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
const _validStaffRoles = {'technician', 'manager', 'biologist'};

String _newInviteCode() {
  final random = Random.secure();
  final rawCode = List.generate(
    20,
    (_) => _inviteAlphabet[random.nextInt(_inviteAlphabet.length)],
  ).join();
  return RegExp(r'.{4}').allMatches(rawCode).map((match) => match[0]).join('-');
}

String _normalizeInviteCode(String value) {
  final code = value.replaceAll('-', '').toUpperCase();
  if (!RegExp(r'^[0123456789ABCDEFGHJKMNPQRSTVWXYZ]{20}$').hasMatch(code)) {
    throw const FormatException('Le code d’invitation est invalide.');
  }
  return code;
}

String _hashInviteCode(String value) {
  final code = _normalizeInviteCode(value);
  return sha256.convert(utf8.encode(code)).toString();
}

({String name, String mode}) _validatedTankSettings(String name, String mode) {
  final trimmedName = name.trim();
  final trimmedMode = mode.trim();
  if (trimmedName.isEmpty || trimmedName.length > 100) {
    throw ArgumentError('Tank name must contain 1 to 100 characters.');
  }
  final normalizedMode = trimmedMode.isEmpty ? 'AUTO (Vision)' : trimmedMode;
  if (normalizedMode.length > 50) {
    throw ArgumentError('Tank mode must be 50 characters or fewer.');
  }
  return (name: trimmedName, mode: normalizedMode);
}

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
  final Set<String> _knownAlertIds = {};
  bool _hasServerAlertBaseline = false;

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
  String? authenticationError;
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

  Future<bool> sendVerificationEmailForPendingUser() async {
    final user = _auth?.currentUser;
    if (user == null || user.emailVerified) return false;

    try {
      await user.sendEmailVerification();
      authenticationError = 'E-mail de vérification envoyé.';
      notifyListeners();
      return true;
    } on FirebaseAuthException catch (error) {
      debugPrint(
        'Erreur envoi de vérification Firebase (${error.code}): ${error.message}',
      );
      authenticationError = 'Impossible d’envoyer l’e-mail de vérification.';
      notifyListeners();
      return false;
    }
  }

  Future<bool> refreshPendingEmailVerification() async {
    final auth = _auth;
    final user = auth?.currentUser;
    if (auth == null || user == null) return false;

    try {
      await user.reload();
      final refreshedUser = auth.currentUser;
      if (refreshedUser == null) return false;
      await refreshedUser.getIdToken(true);
      if (refreshedUser.emailVerified) {
        final staffMember = await _staffMemberFor(refreshedUser);
        if (staffMember != null) {
          currentUser = staffMember;
          authenticationError = null;
          notifyListeners();
          await startRealtimeSync();
          return true;
        }
        authenticationError =
            'E-mail vérifié. Saisissez votre code d’invitation.';
      } else {
        authenticationError = 'Votre adresse e-mail n’est pas encore vérifiée.';
      }
      notifyListeners();
      return refreshedUser.emailVerified;
    } on FirebaseAuthException catch (error) {
      debugPrint(
        'Erreur vérification email Firebase (${error.code}): ${error.message}',
      );
      authenticationError = 'Impossible de vérifier l’état de l’e-mail.';
      notifyListeners();
      return false;
    } on FirebaseException catch (error) {
      debugPrint('Erreur chargement du profil après vérification: $error');
      authenticationError = 'Impossible de vérifier l’état du compte.';
      notifyListeners();
      return false;
    }
  }

  Future<bool> redeemInvite(String code) async {
    final auth = _auth;
    final firestore = _firestore;
    if (auth == null || firestore == null || auth.currentUser == null) {
      authenticationError = 'Connectez-vous avant d’utiliser une invitation.';
      return false;
    }

    try {
      await auth.currentUser!.reload();
      final refreshedUser = auth.currentUser;
      if (refreshedUser == null) {
        authenticationError = 'La session a expiré. Connectez-vous à nouveau.';
        return false;
      }
      if (!refreshedUser.emailVerified) {
        authenticationError =
            'Vérifiez votre adresse e-mail avant d’utiliser le code.';
        notifyListeners();
        return false;
      }
      await refreshedUser.getIdToken(true);

      final email = refreshedUser.email;
      if (email == null || email.isEmpty) {
        authenticationError = 'Le compte ne possède pas d’adresse e-mail.';
        notifyListeners();
        return false;
      }

      final inviteId = _hashInviteCode(code);
      final inviteRef = firestore.collection('invites').doc(inviteId);
      final staffRef = firestore.collection('staff').doc(refreshedUser.uid);
      final displayName = refreshedUser.displayName?.trim() ?? '';
      final name = displayName.isEmpty ? email.split('@').first : displayName;
      if (name.length > 100) {
        authenticationError = 'Le nom du compte est trop long.';
        notifyListeners();
        return false;
      }

      await firestore.runTransaction((transaction) async {
        final inviteSnapshot = await transaction.get(inviteRef);
        final staffSnapshot = await transaction.get(staffRef);
        final invite = inviteSnapshot.data();
        if (!inviteSnapshot.exists ||
            invite == null ||
            invite['usedAt'] != null ||
            invite['usedByUid'] != null ||
            invite['createdAt'] is! Timestamp ||
            invite['email'] != email.toLowerCase() ||
            !_validStaffRoles.contains(invite['role'])) {
          throw StateError(
            'Code invalide, expiré, déjà utilisé ou associé à un autre e-mail.',
          );
        }
        if (staffSnapshot.exists) {
          throw StateError('Ce compte est déjà activé.');
        }

        transaction.update(inviteRef, {
          'usedAt': FieldValue.serverTimestamp(),
          'usedByUid': refreshedUser.uid,
        });
        transaction.set(staffRef, {
          'name': name,
          'email': email,
          'role': invite['role'],
          'active': true,
          'inviteId': inviteId,
          'createdAt': FieldValue.serverTimestamp(),
        });
      });

      final staffMember = await _staffMemberFor(refreshedUser);
      if (staffMember == null) {
        authenticationError =
            'Activation impossible. Contactez un administrateur.';
        notifyListeners();
        return false;
      }

      currentUser = staffMember;
      authenticationError = null;
      notifyListeners();
      await startRealtimeSync();
      return true;
    } on FormatException catch (error) {
      authenticationError = error.message;
      notifyListeners();
      return false;
    } on StateError catch (error) {
      authenticationError = error.message;
      notifyListeners();
      return false;
    } on FirebaseException catch (error) {
      debugPrint('Erreur activation invitation Firebase: $error');
      authenticationError = error.code == 'permission-denied'
          ? 'Code invalide, expiré, déjà utilisé ou associé à un autre e-mail.'
          : 'Impossible de vérifier cette invitation. Réessayez plus tard.';
      notifyListeners();
      return false;
    }
  }

  Future<String> createInvite({
    required String email,
    required String role,
  }) async {
    if (currentUser?.role != StaffRole.manager) {
      throw StateError('Only a manager can create staff invitations.');
    }

    final authUser = _auth?.currentUser;
    final firestore = _firestore;
    if (authUser == null || firestore == null) {
      throw StateError('Firebase is not initialized.');
    }

    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(normalizedEmail) ||
        !_validStaffRoles.contains(role)) {
      throw ArgumentError('Provide a valid email address and staff role.');
    }

    final code = _newInviteCode();
    final inviteId = _hashInviteCode(code);
    await firestore.collection('invites').doc(inviteId).set({
      'email': normalizedEmail,
      'role': role,
      'createdByUid': authUser.uid,
      'createdAt': FieldValue.serverTimestamp(),
      'usedAt': null,
      'usedByUid': null,
    });
    return code;
  }

  bool get hasPendingActivation =>
      currentUser == null && _auth?.currentUser != null;
  bool get pendingUserEmailVerified =>
      _auth?.currentUser?.emailVerified ?? false;
  String? get pendingUserEmail => _auth?.currentUser?.email;

  String _activationMessage(User user) => user.emailVerified
      ? 'Compte non activé. Saisissez votre code d’invitation.'
      : 'Vérifiez votre adresse e-mail, puis saisissez votre code d’invitation.';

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
      if (user != null) {
        final staffMember = await _staffMemberFor(user);
        if (staffMember == null) {
          authenticationError = _activationMessage(user);
          connectionStatusMessage = authenticationError!;
        } else {
          currentUser = staffMember;
        }
      }
      initializationError = null;
    } catch (error) {
      initializationError = error.toString();
    }
    notifyListeners();

    if (currentUser != null) await startRealtimeSync();
  }

  Future<StaffMember?> _staffMemberFor(User user) async {
    final firestore = _firestore;
    final email = user.email;
    if (firestore == null ||
        email == null ||
        email.isEmpty ||
        !user.emailVerified) {
      return null;
    }

    final document = await firestore.collection('staff').doc(user.uid).get();
    final profile = document.data();
    if (profile == null ||
        profile['active'] != true ||
        profile['email'] is! String ||
        profile['email'] != email) {
      return null;
    }

    final role = switch (profile['role']) {
      'technician' => StaffRole.technician,
      'manager' => StaffRole.manager,
      'biologist' => StaffRole.biologist,
      _ => null,
    };
    if (role == null) return null;

    final profileName = profile['name'];
    return StaffMember(
      name: profileName is String && profileName.trim().isNotEmpty
          ? profileName.trim()
          : user.displayName ?? email.split('@').first,
      email: email,
      role: role,
    );
  }

  Future<bool> _activateStaffUser(User user) async {
    authenticationError = null;
    final staffMember = await _staffMemberFor(user);
    if (staffMember == null) {
      currentUser = null;
      authenticationError = _activationMessage(user);
      connectionStatusMessage = authenticationError!;
      notifyListeners();
      return false;
    }

    currentUser = staffMember;
    notifyListeners();
    await startRealtimeSync();
    return true;
  }

  Future<bool> login(String email, String password) =>
      loginWithFirebase(email, password);

  Future<bool> loginWithFirebase(String email, String password) async {
    authenticationError = null;
    final auth = _auth;
    if (auth == null) {
      connectionStatusMessage = 'Firebase Auth non initialisé';
      notifyListeners();
      return false;
    }

    final normalizedEmail = email.trim();
    if (normalizedEmail.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(normalizedEmail) ||
        password.isEmpty ||
        password.length > 4096) {
      authenticationError =
          'Saisissez une adresse e-mail et un mot de passe valides.';
      notifyListeners();
      return false;
    }

    try {
      final credential = await auth.signInWithEmailAndPassword(
        email: normalizedEmail,
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw StateError('Firebase n’a retourné aucun utilisateur.');
      }
      return await _activateStaffUser(user);
    } on FirebaseAuthException catch (error) {
      debugPrint('Erreur login Firebase (${error.code}): ${error.message}');
      authenticationError = 'Échec de connexion. Vérifiez vos identifiants.';
      return false;
    } on FirebaseException catch (error) {
      debugPrint('Erreur chargement du profil employé: $error');
      authenticationError =
          'Impossible de vérifier votre accès. Réessayez plus tard.';
      return false;
    }
  }

  Future<bool> registerWithFirebase(
    String name,
    String email,
    String password,
  ) async {
    authenticationError = null;
    final auth = _auth;
    if (auth == null) {
      connectionStatusMessage = 'Firebase Auth non initialisé';
      notifyListeners();
      return false;
    }

    final trimmedName = name.trim();
    final normalizedEmail = email.trim();
    if (trimmedName.isEmpty ||
        trimmedName.length > 100 ||
        normalizedEmail.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(normalizedEmail) ||
        password.length < 6 ||
        password.length > 4096) {
      authenticationError =
          'Vérifiez le nom, l’adresse e-mail et le mot de passe.';
      notifyListeners();
      return false;
    }

    try {
      final credential = await auth.createUserWithEmailAndPassword(
        email: normalizedEmail,
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw StateError('Firebase n’a retourné aucun utilisateur.');
      }
      await user.updateDisplayName(trimmedName);
      await user.sendEmailVerification();
      currentUser = null;
      authenticationError = 'Vérifiez votre adresse e-mail, puis saisissez votre code d’invitation.';
      connectionStatusMessage = authenticationError!;
      notifyListeners();
      return true;
    } on FirebaseAuthException catch (error) {
      debugPrint(
        'Erreur inscription Firebase (${error.code}): ${error.message}',
      );
      authenticationError =
          'Inscription impossible. Vérifiez les informations saisies.';
      return false;
    } on FirebaseException catch (error) {
      debugPrint('Erreur chargement du profil employé: $error');
      authenticationError = 'Compte non autorisé. Contactez un administrateur.';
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
    authenticationError = null;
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
        return await _activateStaffUser(user);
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

      return await _activateStaffUser(user);
    } on FirebaseAuthException catch (error) {
      debugPrint(
        'Erreur connexion Google Firebase (${error.code}): ${error.message}',
      );
      authenticationError = 'Connexion Google impossible.';
      return false;
    } on GoogleSignInException catch (error) {
      debugPrint('Connexion Google annulée ou impossible: $error');
      authenticationError = 'Connexion Google annulée ou impossible.';
      return false;
    } catch (error) {
      debugPrint('Erreur connexion Google: $error');
      authenticationError = 'Connexion impossible ou compte non autorisé.';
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
      await AlertNotificationService.instance.requestPermission();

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
    if (!_hasServerAlertBaseline) {
      if (!snapshot.metadata.isFromCache) {
        _knownAlertIds.addAll(snapshot.docs.map((document) => document.id));
        _hasServerAlertBaseline = true;
      }
    } else {
      for (final change in snapshot.docChanges) {
        if (change.type != DocumentChangeType.added ||
            change.doc.metadata.hasPendingWrites ||
            !_knownAlertIds.add(change.doc.id) ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) {
          continue;
        }

        final data = change.doc.data();
        if (data == null) continue;
        final alert = _alertFromData(change.doc.id, data);
        unawaited(
          AlertNotificationService.instance.showAlert(
            id: alert.id,
            level: alert.level,
            message: alert.message,
          ),
        );
      }
    }

    alerts
      ..clear()
      ..addAll(snapshot.docs.map(_alertFromDocument));
    _updateConnectionState(snapshot.metadata.isFromCache);
    notifyListeners();
  }

  AlertItem _alertFromDocument(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) => _alertFromData(document.id, document.data());

  AlertItem _alertFromData(String id, Map<String, dynamic> data) {
    return AlertItem(
        id: id,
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
    _knownAlertIds.clear();
    _hasServerAlertBaseline = false;
  }

  void selectTank(String id) {
    tank = tanks.firstWhere((item) => item.id == id);
    countHistory.clear();
    _lastRecordedCount = null;
    _applySelectedTankData();
    notifyListeners();
  }

  Future<void> createTank(String name, String mode) async {
    final settings = _validatedTankSettings(name, mode);
    final firestore = _requireFirestore();
    final id = 'tank-${DateTime.now().microsecondsSinceEpoch}';
    await firestore.collection('tanks').doc(id).set({
      'name': settings.name,
      'mode': settings.mode,
      'status': 'NOMINAL',
      'fish_count': 0,
      'feeder_status': 'EN ATTENTE',
      'last_command_ack': 'Aucune commande récente',
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateTank(Tank updatedTank, String name, String mode) async {
    final settings = _validatedTankSettings(name, mode);
    await _requireFirestore().collection('tanks').doc(updatedTank.id).set({
      'name': settings.name,
      'mode': settings.mode,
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
    if (!const {'WARNING', 'CRITICAL'}.contains(level)) {
      throw ArgumentError('Unsupported alert level.');
    }
    if (trimmedMessage.isEmpty || trimmedMessage.runes.length > 500) {
      throw ArgumentError('Alert message must contain 1 to 500 characters.');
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
    if (!const {'REAL', 'FALSE'}.contains(cause)) {
      throw ArgumentError('Unsupported incident cause.');
    }
    await _requireFirestore().collection('alerts').doc(alert.id).update({
      'real_cause': cause,
    });
  }

  Future<void> sendActuatorCommand(String actuator, String action) async {
    final user = currentUser;
    if (user == null || !user.isOperator) {
      throw StateError('Only a technician can send actuator commands.');
    }
    if (actuator != 'feeder' || !const ['OPEN', 'CLOSE'].contains(action)) {
      throw ArgumentError('Unsupported actuator command.');
    }

    await _requireFirestore().collection('tanks').doc(tank.id).set({
      'command': {
        'actuator': actuator,
        'cmd': action,
        'operator': user.email,
        'expires_at': Timestamp.fromDate(
          DateTime.now().add(const Duration(seconds: 30)),
        ),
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
