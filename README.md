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
and `updated_at` fields. The Pi must watch that field and write
`last_command_ack` after processing a command.

## Firebase setup

- Enable Email/Password sign-in in Firebase Authentication.
- Register a Web app in the Firebase project and enable Google sign-in if you
  want Google authentication in the browser. Add the development and deployed
  web hostnames to Firebase Authentication's authorized domains.
- Create a Cloud Firestore database.
- Configure Firestore Security Rules to allow authenticated staff to read the
  tank and alert documents and to perform the app's required updates. Do not
  leave the database in test mode for production.
- Make sure the Android app's `google-services.json` belongs to this Firebase
  project.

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
