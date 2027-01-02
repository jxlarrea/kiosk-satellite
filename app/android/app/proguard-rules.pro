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

# BouncyCastleProvider registers its PKCS#12, PBES2/PKCS#8 and PEM decryptor
# JCA services by class name (needed on Android 7.1-11 where the platform
# Conscrypt PKCS#12 store rejects OpenSSL 3 PBES2/AES-256 client bundles).
# Keep only the PKCS#12, PBE/PBKDF2/scrypt, standard ciphers/digests and
# EC/RSA/X.509 SPIs so R8 still strips unused cipher suites and PQC classes.
-keep class org.bouncycastle.jce.provider.BouncyCastleProvider { *; }
-keep class org.bouncycastle.jce.provider.X509CertificateObject { *; }
-keep class org.bouncycastle.jcajce.provider.keystore.PKCS12* { *; }
-keep class org.bouncycastle.jcajce.provider.keystore.pkcs12.** { *; }
-keep class org.bouncycastle.jcajce.provider.symmetric.AES* { *; }
-keep class org.bouncycastle.jcajce.provider.symmetric.ARC4* { *; }
-keep class org.bouncycastle.jcajce.provider.symmetric.DES* { *; }
-keep class org.bouncycastle.jcajce.provider.symmetric.RC2* { *; }
-keep class org.bouncycastle.jcajce.provider.symmetric.PBEPBKDF1* { *; }
-keep class org.bouncycastle.jcajce.provider.symmetric.PBEPBKDF2* { *; }
-keep class org.bouncycastle.jcajce.provider.symmetric.PBEPKCS12* { *; }
-keep class org.bouncycastle.jcajce.provider.symmetric.OpenSSLPBKDF* { *; }
-keep class org.bouncycastle.jcajce.provider.symmetric.SCRYPT* { *; }
-keep class org.bouncycastle.jcajce.provider.digest.MD5* { *; }
-keep class org.bouncycastle.jcajce.provider.digest.SHA1* { *; }
-keep class org.bouncycastle.jcajce.provider.digest.SHA224* { *; }
-keep class org.bouncycastle.jcajce.provider.digest.SHA256* { *; }
-keep class org.bouncycastle.jcajce.provider.digest.SHA384* { *; }
-keep class org.bouncycastle.jcajce.provider.digest.SHA512* { *; }
-keep class org.bouncycastle.jcajce.provider.drbg.DRBG* { *; }
-keep class org.bouncycastle.jcajce.provider.asymmetric.EC$* { *; }
-keep class org.bouncycastle.jcajce.provider.asymmetric.EdEC* { *; }
-keep class org.bouncycastle.jcajce.provider.asymmetric.RSA* { *; }
-keep class org.bouncycastle.jcajce.provider.asymmetric.X509* { *; }
-keep class org.bouncycastle.jcajce.provider.asymmetric.ec.** { *; }
-keep class org.bouncycastle.jcajce.provider.asymmetric.edec.** { *; }
-keep class org.bouncycastle.jcajce.provider.asymmetric.rsa.** { *; }
-keep class org.bouncycastle.jcajce.provider.asymmetric.x509.** { *; }

# The source is public, so renaming classes buys nothing, and every crash
# report that reaches analytics arrived as `s8.h.a(r8-map-id-...:182)`: a
# frame nobody can read without the mapping file of that exact build,
# which the releases do not carry. Shrinking stays (unused code is still
# dropped); only the renaming stops, and the file and line attributes stay
# so a frame reads `CameraDiagnostics.kt:49`.
-dontobfuscate
-keepattributes SourceFile,LineNumberTable

