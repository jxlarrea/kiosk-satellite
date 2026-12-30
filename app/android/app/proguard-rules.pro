# The native SendSpin engine resolves these from JNI by name (GetMethodID in
# sendspin_jni.cpp); R8 renaming them aborts the runtime with a pending
# NoSuchMethodError at session start.
-keep class me.jxl.kiosk_satellite.sendspin.NativeSendspin { *; }
-keep interface me.jxl.kiosk_satellite.sendspin.NativeSendspinCallbacks { *; }
-keep class * implements me.jxl.kiosk_satellite.sendspin.NativeSendspinCallbacks { *; }

# MediaPipe Tasks (the hand landmarker behind the Show fingers gesture)
# reads its option and result protos by reflection; minified, it fails at
# load with "Field platform_ for ... not found".
-keep class com.google.mediapipe.** { *; }
-keep class com.google.protobuf.** { *; }
-dontwarn com.google.mediapipe.**
# ... and its logger (flogger) finds its caller by walking the stack for a
# class by name, which renaming breaks in Graph's static init.
-keep class com.google.common.flogger.** { *; }
-dontwarn com.google.common.**

# ADB starts this entry point directly from the installed APK.
-keep class me.jxl.kiosk_satellite.updates.UpdateHelper { public static void main(java.lang.String[]); }

# Downloaded plugins link to this separately licensed SDK.
-keep class me.jxl.kiosk.plugins.** { *; }

# Shizuku instantiates the helper by class name in its own process.
-keep class me.jxl.kiosk_satellite.plugins.PluginShizukuService { *; }

# Shizuku loads the self-update service in a process that survives replacement.
-keep class me.jxl.kiosk_satellite.ShizukuUpdateService { *; }

# Shizuku loads the BLE Just Works pairing helper in its privileged process.
-keep class me.jxl.kiosk_satellite.btproxy.ShizukuBtPairingService { *; }

# The source is public, so renaming classes buys nothing, and every crash
# report that reaches analytics arrived as `s8.h.a(r8-map-id-...:182)`: a
# frame nobody can read without the mapping file of that exact build,
# which the releases do not carry. Shrinking stays (unused code is still
# dropped); only the renaming stops, and the file and line attributes stay
# so a frame reads `CameraDiagnostics.kt:49`.
-dontobfuscate
-keepattributes SourceFile,LineNumberTable

