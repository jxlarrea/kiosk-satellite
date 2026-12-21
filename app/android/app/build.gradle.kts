import java.security.MessageDigest
import java.util.Base64
import java.util.Properties
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipOutputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release signing identity. Local builds read android/key.properties
// (git-ignored); CI provides the same four values through the environment.
// Neither present means a contributor build: it falls back to the debug
// key, which runs fine but cannot update a released install.
val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

fun signing(name: String): String? =
    keystoreProperties.getProperty(name) ?: System.getenv(
        "ANDROID_" + name.replace(Regex("([A-Z])"), "_$1").uppercase()
    )

// The Ground Control client key. Local builds read
// android/ground_control_client.properties (git-ignored), CI the
// repository secrets.
val groundControlClient = Properties().apply {
    val f = rootProject.file("ground_control_client.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
val groundControlKeyId = groundControlClient.getProperty("keyId")
    ?: System.getenv("GROUND_CONTROL_CLIENT_KEY_ID") ?: ""
val groundControlKey: String = run {
    val plain = groundControlClient.getProperty("key") ?: System.getenv("GROUND_CONTROL_CLIENT_KEY") ?: ""
    if (plain.isBlank()) return@run ""
    val seed = Base64.getDecoder().decode(plain.trim())
    val pad = MessageDigest.getInstance("SHA-256")
        .digest("$groundControlKeyId/kiosk-satellite".toByteArray())
    Base64.getEncoder().encodeToString(
        ByteArray(seed.size) { i -> (seed[i].toInt() xor pad[i % pad.size].toInt()).toByte() }
    )
}

android {
    namespace = "me.jxl.kiosk_satellite"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    buildFeatures {
        aidl = true
        buildConfig = true
    }
    testOptions.unitTests.isIncludeAndroidResources = true
    // Robolectric installs Conscrypt, whose JVM socket implementation reads InetAddress internals.
    testOptions.unitTests.all {
        it.jvmArgs("--add-opens=java.base/java.net=ALL-UNNAMED")
    }

    // Keep the universal download available alongside --split-per-abi builds.
    splits.abi.isUniversalApk = true

    // AGP's universal split includes dependency ABIs outside Flutter's list.
    // Flutter has no 32-bit x86 engine, so keep those libraries out as before.
    packaging.jniLibs.excludes.add("**/x86/**")
    // The wake word runtime comes from the onnxruntime plugin (ARM only) and
    // Microsoft's AAR (x86_64), see dependencies. Their ARM libraries are the
    // same 1.15.1 build, and the Dart bindings never use the Java JNI bridge.
    // Only the ARM paths: a pickFirst match wins over excludes, so a wider
    // pattern would bring the AAR's x86 library back past the rule above.
    packaging.jniLibs.pickFirsts.add("**/arm64-v8a/libonnxruntime.so")
    packaging.jniLibs.pickFirsts.add("**/armeabi-v7a/libonnxruntime.so")
    packaging.jniLibs.excludes.add("**/libonnxruntime4j_jni.so")
    // LiteRT's GPU delegate comes in with tflite_flutter, which opens it
    // only when a GpuDelegateV2 is made. Nothing here makes one: the wake
    // word runs on XNNPACK and face detection on the CPU, and MediaPipe
    // carries its own GPU code. That is 1.6 to 2.7 MB per ABI nobody loads.
    packaging.jniLibs.excludes.add("**/libtensorflowlite_gpu_jni.so")
    // BouncyCastle's tables for the Picnic signature scheme, 1.2 MB of
    // resources R8 cannot strip. The app uses X25519 and ChaCha20-Poly1305
    // (btproxy) and X.509 certificates (TlsMaterial), never Picnic.
    packaging.resources.excludes.add("org/bouncycastle/pqc/crypto/picnic/**")

    // The face detection model (FaceDetector.kt) is memory-mapped straight
    // out of the APK, which only works on an asset stored uncompressed.
    // MediaPipe reads hand_landmarker.task through AAssetManager in buffer
    // mode, so .task stays compressed.
    androidResources {
        noCompress.add("tflite")
        noCompress.add("onnx")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "me.jxl.kiosk_satellite"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // onnxruntime AAR requires API 24+; also fine for kiosk tablets.
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        buildConfigField("String", "GC_KEY_ID", "\"$groundControlKeyId\"")
        buildConfigField("String", "GC_KEY", "\"$groundControlKey\"")

        externalNativeBuild {
            cmake {
                arguments("-DANDROID_STL=c++_static")
                // Explicit local opt-in for acoustic tests on the two test kiosks.
                val prototype = providers.gradleProperty("kioskEchoPrototype").orNull == "true"
                arguments("-DKIOSK_ECHO_PROTOTYPE=${if (prototype) "ON" else "OFF"}")
                val realtimePrototype = providers.gradleProperty("kioskEchoPrototypeRealtime").orNull == "true"
                arguments("-DKIOSK_ECHO_PROTOTYPE_REALTIME=${if (realtimePrototype) "ON" else "OFF"}")
            }
        }
    }

    // Native SendSpin engine (sendspin-cpp + JNI bridge).
    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    signingConfigs {
        create("release") {
            val storeFilePath = signing("storeFile")
            if (storeFilePath != null) {
                storeFile = file(storeFilePath)
                storePassword = signing("storePassword")
                keyAlias = signing("keyAlias")
                keyPassword = signing("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (signing("storeFile") != null) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            // Only ADDS the JNI keep rules; the R8 baseline the Flutter
            // plugin configures stays as it was.
            proguardFiles("proguard-rules.pro")
        }
        // Same signing as release so a profile build installs OVER the
        // release app (keeping its data) when profiling on a test device.
        getByName("profile") {
            signingConfig = if (signing("storeFile") != null) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

// Flutter adds ABI offsets to split APK version codes. Our updater can move
// between universal and split downloads, so every output needs the same code.
// Split APKs also drop large model assets that their ABI never loads:
// MediaPipe ships no x86_64 native library for hand_landmarker.task, and
// 32-bit ARM never selects the 200K LocalVQE model.
val abiExcludedAssets = mapOf(
    "x86_64" to setOf("assets/hand_landmarker.task"),
    "armeabi-v7a" to setOf("assets/localvqe/localvqe-v1.4-aec-200K-f32.gguf"),
)

android.applicationVariants.configureEach {
    outputs.forEach { output ->
        (output as com.android.build.gradle.api.ApkVariantOutput).versionCodeOverride =
            flutter.versionCode
    }
    val variantOutputs = outputs.map { output ->
        val apkOut = output as com.android.build.gradle.api.ApkVariantOutput
        @Suppress("DEPRECATION")
        val abi = apkOut.getFilter(com.android.build.VariantOutput.FilterType.ABI)
        abi to apkOut.outputFileName
    }
    val signing = signingConfig
    val sdkDir = android.sdkDirectory
    val minSdkVal = android.defaultConfig.minSdk ?: 24
    packageApplicationProvider.configure {
        doLast {
            val store = signing?.storeFile
            if (store == null || !store.isFile) return@doLast
            val toolsDir = sdkDir.resolve("build-tools").listFiles()
                ?.filter { it.isDirectory }
                ?.maxByOrNull { dir ->
                    Regex("\\d+").findAll(dir.name).fold(0L) { acc, m -> acc * 1000 + m.value.toLong() }
                } ?: error("No Android build-tools found under $sdkDir")
            val isWin = System.getProperty("os.name").startsWith("Windows", ignoreCase = true)
            val zipalign = toolsDir.resolve(if (isWin) "zipalign.exe" else "zipalign").absolutePath
            val apksigner = toolsDir.resolve(if (isWin) "apksigner.bat" else "apksigner").absolutePath
            val outDir = outputDirectory.get().asFile
            for ((abi, fileName) in variantOutputs) {
                val excluded = abiExcludedAssets[abi] ?: continue
                val apk = outDir.resolve(fileName)
                if (!apk.isFile) continue
                val stripped = outDir.resolve("$fileName.stripped.tmp")
                val aligned = outDir.resolve("$fileName.aligned.tmp")
                var removedAny = false
                ZipFile(apk).use { zip ->
                    if (excluded.none { zip.getEntry(it) != null }) return@use
                    ZipOutputStream(stripped.outputStream().buffered()).use { zos ->
                        val entries = zip.entries()
                        while (entries.hasMoreElements()) {
                            val entry = entries.nextElement()
                            val name = entry.name
                            if (name in excluded) {
                                removedAny = true
                                continue
                            }
                            if (name.startsWith("META-INF/") && (
                                    name == "META-INF/MANIFEST.MF" ||
                                    name.endsWith(".SF") ||
                                    name.endsWith(".RSA") ||
                                    name.endsWith(".DSA") ||
                                    name.endsWith(".EC")
                                )
                            ) {
                                continue
                            }
                            val copy = ZipEntry(name)
                            copy.time = entry.time
                            if (entry.method == ZipEntry.STORED) {
                                copy.method = ZipEntry.STORED
                                copy.size = entry.size
                                copy.compressedSize = entry.size
                                copy.crc = entry.crc
                            } else {
                                copy.method = ZipEntry.DEFLATED
                            }
                            zos.putNextEntry(copy)
                            zip.getInputStream(entry).use { it.copyTo(zos) }
                            zos.closeEntry()
                        }
                    }
                }
                if (!removedAny) {
                    stripped.delete()
                    continue
                }
                try {
                    val alignProc = ProcessBuilder(zipalign, "-f", "-p", "4", stripped.absolutePath, aligned.absolutePath)
                        .redirectErrorStream(true).start()
                    val alignOut = alignProc.inputStream.bufferedReader().readText()
                    check(alignProc.waitFor() == 0) { "zipalign failed for $fileName: $alignOut" }
                    val signProc = ProcessBuilder(
                        apksigner, "sign",
                        "--ks", store.absolutePath,
                        "--ks-key-alias", signing.keyAlias ?: "",
                        "--ks-pass", "pass:${signing.storePassword ?: ""}",
                        "--key-pass", "pass:${signing.keyPassword ?: signing.storePassword ?: ""}",
                        "--min-sdk-version", minSdkVal.toString(),
                        "--out", apk.absolutePath,
                        aligned.absolutePath,
                    ).redirectErrorStream(true).start()
                    val signOut = signProc.inputStream.bufferedReader().readText()
                    check(signProc.waitFor() == 0) { "apksigner failed for $fileName: $signOut" }
                } finally {
                    stripped.delete()
                    aligned.delete()
                }
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// See the LiteRT note in dependencies: tflite_flutter pins 1.4.0, the one
// release whose native library cannot load on Android 7.
val litertVersion = "1.4.2"

configurations.all {
    resolutionStrategy {
        force(
            "com.google.ai.edge.litert:litert:$litertVersion",
            "com.google.ai.edge.litert:litert-gpu:$litertVersion",
        )
    }
}

dependencies {
    implementation("dev.rikka.shizuku:api:13.1.5")
    implementation("dev.rikka.shizuku:provider:13.1.5")
    // Match flutter_inappwebview for renderer recovery on older Android versions.
    implementation("androidx.webkit:webkit:1.14.0")
    // CameraX for low-cost motion detection and barcode scanning.
    // Ceiling: 1.5.x is the last line whose Camera2Config is the legacy
    // camera2 backend. 1.6.0 replaced it with camera-pipe (CXCP) with no
    // opt-out, and on some LIMITED-level HALs that backend pegs a core for
    // as long as the camera is bound (issue #164, Galaxy Tab S6 Lite).
    // The root build.gradle.kts forces every subproject onto this version,
    // so bump the two together only after camera-pipe is proven out on
    // limited hardware.
    val cameraxVersion = "1.5.1"
    implementation("androidx.camera:camera-core:$cameraxVersion")
    implementation("androidx.camera:camera-camera2:$cameraxVersion")
    implementation("androidx.camera:camera-lifecycle:$cameraxVersion")

    // LiteRT for the screensaver's face detection (FaceDetector.kt) and,
    // through tflite_flutter, the wake word engine. The plugin (0.12.1)
    // pins 1.4.0 as an implementation dependency, so the app's own Kotlin
    // cannot see it without naming it here, and the force below keeps the
    // build on one copy.
    //
    // The version is constrained by Android 7 (issue #331): the native
    // library of 1.4.0 alone imports strtod_l, a libc call bionic only
    // grew at API 26, so on API 24/25 it cannot be loaded at all (1.3.0,
    // 1.4.1 and 1.4.2 are clean). Before bumping, check the new AAR:
    //   readelf --dyn-syms -W jni/arm64-v8a/libtensorflowlite_jni.so \
    //     | grep strtod_l
    // must print nothing, on every ABI. VisionRuntime.kt probes the load
    // on Android 7 and both settings surfaces say so when it fails.
    //
    // The second constraint is devices that take CPU cores offline at idle
    // (the MediaTek Echo Shows, issue #416). Every 1.x release bundles a
    // Ruy older than its November 2023 cpuinfo null checks, so the first
    // matrix multiply a built-in kernel runs walks the cache topology and
    // dereferences null when a core sharing a cache is offline at that
    // moment: SIGSEGV at TfLiteInterpreterInvoke, one cold start in three
    // on an Echo Show 8. XNNPACK does not use Ruy, so the wake word isolate
    // applies XNNPACK by hand with variable operators on, which takes every
    // node of the microWakeWord models (xnnpack_variable_ops.dart); 1.4.0
    // happened to delegate them fully by default, 1.3.0, 1.4.1 and 1.4.2 do
    // not. Before bumping, repeat the check on an Echo Show with the cores
    // held offline (adb root): echo 0 > /proc/hps/enabled, echo 0 >
    // /sys/devices/system/cpu/cpu{1,2,3}/online, then restart the app on
    // microWakeWord a few times and read logcat -b crash; the probeMww
    // command with compare: true shows both setups' outputs side by side.
    // Put hps back to 1 afterwards.
    implementation("com.google.ai.edge.litert:litert:$litertVersion")
    // MediaPipe Tasks: the hand landmarker (palm detection, tracking,
    // smoothing and the full landmark model in one graph) behind the Show
    // fingers gesture. Same constraint as LiteRT above: 0.10.28 and later
    // import strtod_l (libmediapipe_tasks_vision_jni.so) and fail to load
    // on Android 7; 0.10.26.1 is the newest clean release.
    implementation("com.google.mediapipe:tasks-vision:0.10.26.1")

    // ONNX Runtime for vsWakeWord, openWakeWord and custom wake models. The
    // onnxruntime plugin (1.4.1) bundles Microsoft's 1.15.1 libraries for
    // ARM only, so x86_64 devices (BlissOS, ChromeOS) could not start the
    // wake word. This is the AAR those libraries come from, which also ships
    // x86_64. Keep it on the plugin's ORT version: the IR 9 ceiling in
    // onnx_ir.dart and the generated C API bindings both assume 1.15.
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.15.1")

    // Media3 ExoPlayer for streamed Voice Satellite sounds (TTS): its whole
    // pipeline runs in-process, so the output is an app-owned AudioTrack
    // whose device pin OEM audio policies honor where MediaPlayer's is
    // ignored (issue #93). Only the core module: sounds are progressive
    // audio, no DASH/HLS/UI.
    implementation("androidx.media3:media3-exoplayer:1.10.1")

    // SendSpin synchronized-audio player (me.jxl.kiosk_satellite.sendspin).
    // kotlinx-serialization-json is used only through its JSON tree API
    // (buildJsonObject / parseToJsonElement), so the serialization compiler
    // plugin is not required.
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")

    // Bluetooth proxy (me.jxl.kiosk_satellite.btproxy): the ESPHome native
    // API requires Noise_NNpsk0_25519_ChaChaPoly_SHA256, and the platform
    // JCA only grows X25519 at API 33 (minSdk is 24). BouncyCastle's
    // lightweight (non-JCA) API provides X25519 + ChaCha20Poly1305 on every
    // supported level; R8 strips all but the referenced primitives from the
    // release build.
    implementation("org.bouncycastle:bcprov-jdk18on:1.78.1")
    implementation("org.bouncycastle:bcpkix-jdk18on:1.78.1")

    // The btproxy protocol layer is deliberately Android-free so it runs
    // under plain JVM unit tests, where a real aioesphomeapi client can
    // exercise the wire format end to end.
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.16.1")
    testImplementation("org.json:json:20240303")
    testImplementation("org.jetbrains.kotlin:kotlin-test-junit:2.3.20")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.9.0")
}

// The remote admin UI ships minified. tool/build_remote_ui.mjs turns
// remote-ui/ (the tracked sources) into assets/remote-ui/ (gitignored),
// and Flutter bundles the result. It runs before Flutter's own compile
// step so a plain `flutter build apk` never ships stale or readable modules.
val buildRemoteUi = tasks.register<Exec>("buildRemoteUi") {
    val app = rootProject.projectDir.parentFile
    workingDir = app
    commandLine("node", "tool/build_remote_ui.mjs")
    inputs.dir(app.resolve("remote-ui"))
    inputs.file(app.resolve("package.json"))
    inputs.file(app.resolve("tool/build_remote_ui.mjs"))
    outputs.dir(app.resolve("assets/remote-ui"))
}
tasks.matching { it.name.startsWith("compileFlutterBuild") }.configureEach {
    dependsOn(buildRemoteUi)
    doFirst {
        rootProject.projectDir.parentFile.resolve(".dart_tool/flutter_build")
            .listFiles()?.forEach { dir ->
                dir.resolve("gen_l10n_inputs_and_outputs.json").delete()
                dir.resolve("gen_localizations.d").delete()
                dir.resolve("gen_localizations.stamp").delete()
            }
    }
}

// Resource-backed JVM tests package the assets Flutter contributes.
tasks.matching { it.name.startsWith("package") && it.name.endsWith("UnitTestForUnitTest") }.configureEach {
    val variant = name.removePrefix("package").removeSuffix("UnitTestForUnitTest")
    dependsOn("copyFlutterAssets$variant")
}
