# Smart Hatchery Pro

The Flutter app uses Firebase Authentication for staff sign-in and Cloud
Firestore for live hatchery data. The app listens to Firestore snapshots; it
does not connect to MQTT.

## Firestore data contract

The Raspberry Pi should write telemetry to `tanks/n1`:

| Field | Type | Example |
| --- | --- | --- |
| `name` | string | `Bassin Nurserie N1` |
| `mode` | string | `AUTO (Vision)` |
| `status` | string | `NOMINAL` |
| `fish_count` | number | `18` |
| `water_temperature` | number (°C) | `24.6` |
| `water_temperature_updated_at` | timestamp | Firestore server timestamp |
| `feeder_status` | string | `EN ATTENTE` |
| `last_command_ack` | string | `Commande OPEN exécutée` |
| `last_updated` | timestamp | Firestore server timestamp |

Example Raspberry Pi writer using the Firebase Admin SDK:

```python
import firebase_admin
from firebase_admin import credentials, firestore

credential = credentials.Certificate(
    "/etc/fishapp/firebase-service-account.json"
)
firebase_admin.initialize_app(credential)
db = firestore.client()

def publish_telemetry(fish_count, feeder_status, water_temperature):
    db.collection("tanks").document("n1").set(
        {
            "fish_count": int(fish_count),
            "feeder_status": feeder_status,
            "water_temperature": float(water_temperature),
            "water_temperature_updated_at": firestore.SERVER_TIMESTAMP,
            "last_updated": firestore.SERVER_TIMESTAMP,
        },
        merge=True,
    )
```

The dashboard displays `water_temperature` in °C and shows no reading until the
sensor publishes a numeric value. Meal plans are stored by tank in
`feeding_plans`, keyed by local date (`YYYY-MM-DD`); each day's value is a list
of meals such as `[{"time": "08:00", "cancelled": false}]`. The initial daily
schedule is 08:00, 10:00, 12:00, 14:00, 16:00, 18:00, and 20:00. Staff can edit,
add, cancel, restore, or remove meals in the app. Today's plan shows past,
upcoming, and next meals with a minute-refreshed countdown. These statuses are
based on planned times and do not confirm that feed was actually dispensed. The
displayed 20 g/m³ per-meal target is not converted into grams because tank N1's
volume has not yet been confirmed.

Install `firebase-admin` on the Pi and keep the service-account JSON out of
source control. Use a dedicated service account with only the access it needs.
The Admin SDK bypasses Firestore Security Rules, so protect the credential file.

The app also stores alerts in the top-level `alerts` collection. Actuator
commands are written to `tanks/n1.command` with `actuator`, `cmd`, `operator`,
`expires_at`, and `updated_at` fields. The Pi must reject commands after
`expires_at`, validate the supported actuator/action pair again, and write
`last_command_ack` after processing a command. Firestore rules cannot protect
the Pi's local actuator interface; the Pi must independently authenticate and
validate every command.

## Firebase setup

- Enable Email/Password sign-in in Firebase Authentication.
- Keep email verification enabled; verified email is required for staff access.
- Register a Web app in the Firebase project and enable Google sign-in if you
  want Google authentication in the browser. Add the development and deployed
  web hostnames to Firebase Authentication's authorized domains.
- Create a Cloud Firestore database.
- Provision at least one verified manager account as described below before
  deploying. Then publish the Firestore rules with
  `firebase deploy --only firestore:rules --project fishapp-8d1b5`.
  This invitation flow uses Firebase Authentication and Firestore only; it does
  not require Cloud Functions or the Blaze plan. Free-plan quotas still apply.
  Do not leave the database in test mode for production.
- Make sure the Android app's `google-services.json` belongs to this Firebase
  project.
- Register the iOS app with its exact bundle identifier and add its
  `GoogleService-Info.plist` to the Runner target in Xcode for Firebase
  initialization. The app shows local alert notifications on Android and iOS
  while it is open. This uses the existing Firestore listener and does not
  require Cloud Functions, FCM, or a billing plan. Notifications are not
  delivered while the app is backgrounded or closed.

### Provisioning staff access

Before deploying, an administrator must create a Firestore document at
`staff/{firebase-auth-uid}` for at least one verified manager. Otherwise nobody
will be able to issue invitations or access hatchery data. The document must
contain `name` (string), `email` (exactly matching the Firebase Auth email),
`role` (`manager`), and `active` (`true`). Provision this initial manager
through a trusted administrator account. Afterward, the app can create a staff
profile only by atomically redeeming a valid invitation.

All active staff can read tank and alert data, edit feeding plans, create alerts,
and acknowledge alerts. Technicians can send the supported feeder commands.
Managers can create, edit, and delete tanks and delete alerts. Biologists and
managers can record an alert's real cause. Removing a staff document or setting
`active` to `false` blocks subsequent Firestore access.

After deploying the rules, a manager can create an email-bound, 24-hour
invitation from the person-add button in the app. The app generates a random
code; it is not stored in local SQLite. Only its SHA-256 hash and invitation
metadata are stored in Firestore. Give the displayed code only to its intended
recipient; they register with that email, verify it, then sign in and redeem
the code on the login screen. Firestore rules require the invitation and staff
profile to be consumed/created together, bind redemption to the invited email,
and prevent re-use. Clients cannot list invitations or create staff profiles
without a valid invitation.

For web, provide the Firebase Web app's API key, app ID, sender ID, and project
ID in `lib/firebase_options.dart`. This file contains the Web app config from
Firebase Console; the Android app continues to use its native Firebase config.
No extra arguments are required to run or build the web app:

```shell
flutter run -d chrome
flutter build web
```

## Run

```shell
flutter pub get
flutter run
```

## Android release build

Release builds must use a private upload keystore; the debug signing key is not
used for release. Create one locally:

```shell
keytool -genkey -v -keystore android/app/upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Create `android/key.properties` (already ignored by Git) with the keystore
passwords and alias:

```properties
storePassword=<keystore-password>
keyPassword=<key-password>
keyAlias=upload
storeFile=upload-keystore.jks
```

Build an obfuscated APK and keep the symbol files private for crash analysis:

```shell
flutter build apk --release --obfuscate --split-debug-info=build/debug-info
```
