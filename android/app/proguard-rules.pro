# Flutter's own rules ship with the Flutter Gradle plugin. Keep the plugin
# classes that are reached by reflection or JNI so a shrunk release still runs.
-keep class io.flutter.plugins.** { *; }
-keep class androidx.health.connect.** { *; }
-keep class androidx.health.** { *; }
-dontwarn com.google.android.play.core.**
