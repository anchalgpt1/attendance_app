# Attendance

Flutter app (Android + iOS, phones and tablets) for daily attendance, built
the same way as the Quote App: Firebase anonymous sign-in, a name prompt on
first launch, and `employee` / `manager` roles stored in Firestore.

* **Employees** check in and check out once per day and see their history.
* **Managers** see everyone's attendance for any day (who is present, who is
  still working, hours worked).

## Firebase setup (one time)

1. Create (or reuse) a Firebase project and add an **Android** app with
   package `com.app.attendance_app` and an **iOS** app with bundle ID
   `com.app.attendanceApp`.
2. Enable **Authentication → Sign-in method → Anonymous**.
3. Create a **Firestore Database**.
4. Put the keys in `lib/firebase_options.dart` (replace the `TODO` values),
   or run `flutterfire configure`, which writes that file for you.
   Optionally also drop `google-services.json` into `android/app/` and
   `GoogleService-Info.plist` into `ios/Runner/`.
5. Paste `firestore.rules` into Firestore Database → Rules and **Publish**.

Until step 4 is done the app shows "Firebase is not set up yet".

## Making someone a Manager

1. Ask them to open the app once and enter their name.
2. Firebase console → Firestore → collection **`ATTENDANCE_users`**.
3. Open the document whose `name` is theirs and change **`role`** from
   `"employee"` to **`"manager"`**.

The app switches to the manager screen immediately.

## Data (Firestore)

All collections are prefixed `ATTENDANCE_`, so the Firebase project can be
shared with other apps (e.g. the Quote App).

| Collection | Holds |
|---|---|
| `ATTENDANCE_users/{uid}` | `name`, `role` (`employee` / `manager`) |
| `ATTENDANCE_records/{uid}_{yyyy-MM-dd}` | `uid`, `name`, `date`, `checkIn`, `checkOut` (device time) and `checkInServer`, `checkOutServer` (server time) |

## Running

```sh
flutter pub get
flutter run
flutter test
```
