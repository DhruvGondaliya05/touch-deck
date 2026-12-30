# Keep Flutter + Touch Deck MethodChannel/EventChannel bridge entry points.
-keep class com.touchdeck.touch_deck_mobile.** { *; }

# Keep flutter_rust_bridge and native JNI hooks.
-keep class com.sun.jna.** { *; }
-keepclassmembers class * extends com.sun.jna.Structure { *; }
-keep class io.flutter.embedding.** { *; }
-dontwarn com.sun.jna.**

# Flutter embedding references optional Play Core deferred-components classes.
-dontwarn com.google.android.play.core.**

# Keep ML Kit / mobile_scanner barcode scanning classes.
-keep class com.google.mlkit.** { *; }
-keep class dev.steenbakker.mobile_scanner.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn com.google.android.gms.**
