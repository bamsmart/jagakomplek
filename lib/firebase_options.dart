// File generated from Firebase CLI SDK configs (`jagakomplek` Android + Web).
// Client Firebase options are public identifiers (not private server secrets).
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with the Jaga Komplek Firebase project.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions belum dikonfigurasi untuk platform ini ($defaultTargetPlatform).',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyAFuqHLmO8bFNKWnWFHOSpeqoRM33WBRVg',
    appId: '1:290242068139:web:d673a6857730a9462841ee',
    messagingSenderId: '290242068139',
    projectId: 'jagakomplek',
    authDomain: 'jagakomplek.firebaseapp.com',
    storageBucket: 'jagakomplek.firebasestorage.app',
    measurementId: 'G-GPK82NPXQ0',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyCzkKPwCxXkHXtELds7weO0Mil78iLehm0',
    appId: '1:290242068139:android:671db81b919f4bf22841ee',
    messagingSenderId: '290242068139',
    projectId: 'jagakomplek',
    storageBucket: 'jagakomplek.firebasestorage.app',
  );
}
