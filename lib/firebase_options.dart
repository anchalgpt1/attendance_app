// Firebase settings for this app.
//
// NOT CONFIGURED YET. Fill these in from the Firebase console
// (Project settings → Your apps), or run `flutterfire configure` which
// overwrites this file. Until then the app shows a "Firebase is not set up"
// screen instead of crashing.

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    final options = switch (defaultTargetPlatform) {
      TargetPlatform.android => android,
      TargetPlatform.iOS => ios,
      TargetPlatform.macOS => ios,
      _ => throw UnsupportedError(
        'Firebase is only configured for Android and iOS.',
      ),
    };
    if (options.apiKey.startsWith('TODO')) {
      throw StateError('Add your Firebase keys to lib/firebase_options.dart.');
    }
    return options;
  }

  static const android = FirebaseOptions(
    apiKey: 'TODO-android-api-key',
    appId: 'TODO-android-app-id',
    messagingSenderId: 'TODO',
    projectId: 'TODO',
    storageBucket: 'TODO',
  );

  static const ios = FirebaseOptions(
    apiKey: 'TODO-ios-api-key',
    appId: 'TODO-ios-app-id',
    messagingSenderId: 'TODO',
    projectId: 'TODO',
    storageBucket: 'TODO',
    iosBundleId: 'com.app.attendanceApp',
  );
}
