# Release builds are shrunk by R8. These keep the classes that plugins
# reach by reflection or from native code, so they still work after shrinking.

# WebRTC (Listen Together)
-keep class org.webrtc.** { *; }
-dontwarn org.webrtc.**
-keep class com.cloudwebrtc.webrtc.** { *; }

# Notifications (flutter_local_notifications uses Gson)
-keep class com.dexterous.** { *; }
-keepattributes Signature
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken

# Background playback
-keep class com.ryanheise.** { *; }

# In-app updates
-keep class sk.fourq.otaupdate.** { *; }

# Referenced by Flutter's deferred components, not used by Ripple
-dontwarn com.google.android.play.core.**

# Crash reports: keep file names and line numbers in stack traces
-keepattributes SourceFile,LineNumberTable
-keep public class * extends java.lang.Exception
