# Wumi Health Android R8 / ProGuard release rules (zero secrets).

# Keep Flutter embedding & Play Core classes used reflectively.
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class com.google.android.play.core.** { *; }

# Keep Kotlin metadata & Parcelable creators.
-keepattributes *Annotation*
-keepclassmembers class * implements android.os.Parcelable {
  public static final android.os.Parcelable$Creator CREATOR;
}

# Strip verbose/debug Android log calls in release builds to prevent accidental PII/PHI leaks.
-assumenosideeffects class android.util.Log {
  public static boolean isLoggable(java.lang.String, int);
  public static int v(...);
  public static int d(...);
  public static int i(...);
}

# Flutter optional Play Store deferred components (not bundled in standard APK)
-dontwarn com.google.android.play.core.**
