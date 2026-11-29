// Firebase settings for project `attendance-app-d3a5a`, taken from
// android/app/google-services.json and ios/Runner/GoogleService-Info.plist.

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform => switch (defaultTargetPlatform) {
    TargetPlatform.android => android,
    TargetPlatform.iOS => ios,
    TargetPlatform.macOS => ios,
    _ => throw UnsupportedError(
      'Firebase is only configured for Android and iOS.',
    ),
  };

  static const android = FirebaseOptions(
    apiKey: 'AIzaSyDypBpA4recn6EQmpHd40cgisDfeOA3Rio',
    appId: '1:995751043281:android:147a6f54a9745ae59c25f0',
    messagingSenderId: '995751043281',
    projectId: 'attendance-app-d3a5a',
    storageBucket: 'attendance-app-d3a5a.firebasestorage.app',
  );

  static const ios = FirebaseOptions(
    apiKey: 'AIzaSyDiSQSHRhkGZ1I-q_Y_vKxSi3oyBk4MfEQ',
    appId: '1:995751043281:ios:af75d244ad3648da9c25f0',
    messagingSenderId: '995751043281',
    projectId: 'attendance-app-d3a5a',
    storageBucket: 'attendance-app-d3a5a.firebasestorage.app',
    iosBundleId: 'com.app.attendanceApp',
  );
}
