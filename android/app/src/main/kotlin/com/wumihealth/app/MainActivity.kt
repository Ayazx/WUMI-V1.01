package com.wumihealth.app

import io.flutter.embedding.android.FlutterFragmentActivity

// local_auth (AUTH-11) requires a FragmentActivity host on Android: the
// BiometricPrompt is shown via the AndroidX biometric library, which attaches to
// the activity's FragmentManager. A plain FlutterActivity throws
// `no_fragment_activity` from authenticate(). FlutterFragmentActivity is the
// drop-in, Flutter-supported base (01-RESEARCH.md / pub.dev local_auth setup).
class MainActivity : FlutterFragmentActivity()
