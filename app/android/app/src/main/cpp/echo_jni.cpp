// Software echo cancellation for realtime conversations: WebRTC's audio
// processing module (AEC3) over the microphone, with the assistant's voice
// as it plays as the reference. Driven by SoftwareEcho.kt, which feeds both
// directions from the capture thread, 10 ms at a time.

#include <jni.h>

#include <android/log.h>

#include <cstdint>
#include <cstring>
#include <mutex>
#include <algorithm>
#include <chrono>
#include <cmath>

#include <memory>
#include <optional>

#include "echo_config.h"
#include "api/audio/echo_control.h"
#include "modules/audio_processing/aec3/echo_canceller3.h"
#include "modules/audio_processing/include/audio_processing.h"

#ifdef KIOSK_ECHO_PROTOTYPE
#include "kiosk_echo_prototype.h"
#endif

namespace {

constexpr const char* kTag = "SoftwareEcho";

// Realtime acoustic tests have not passed. Keep their opt-in separate from calls.
#ifdef KIOSK_ECHO_PROTOTYPE_REALTIME
constexpr bool kPrototypeRealtime = true;
#else
constexpr bool kPrototypeRealtime = false;
#endif

struct Echo {
    rtc::scoped_refptr<webrtc::AudioProcessing> apm;
    webrtc::StreamConfig capture;
    webrtc::StreamConfig render;
    std::mutex lock;
#ifdef KIOSK_ECHO_PROTOTYPE
    std::unique_ptr<kiosk::EchoPrototype> prototype;
    float reference[160]{};
#endif
};

Echo* from(jlong handle) { return reinterpret_cast<Echo*>(handle); }

// AEC3 as the module builds it, but with its initial phase adapting like
// the rest. The canceller starts that phase over at every echo path change
// (each new sound can be one), runs faster filters through it, and swaps to
// its usual ones two and a half seconds in. The swap loosened its hold on
// the echo right there, and realtime answers leaked two to three seconds in.
class Aec3Factory : public webrtc::EchoControlFactory {
public:
    Aec3Factory() : config_(kiosk::EchoConfig()) {}

    std::unique_ptr<webrtc::EchoControl> Create(
        int sample_rate_hz, int num_render_channels, int num_capture_channels) override {
        return std::make_unique<webrtc::EchoCanceller3>(
            config_, std::nullopt, sample_rate_hz, num_render_channels, num_capture_channels);
    }

private:
    webrtc::EchoCanceller3Config config_;
};


}  // namespace

extern "C" JNIEXPORT jlong JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeCreate(
    JNIEnv*, jclass, jint captureRate, jint renderRate, jboolean noiseSuppression,
    jboolean intercom, jboolean realtime) {
    auto apm = webrtc::AudioProcessingBuilder()
                   .SetEchoControlFactory(std::make_unique<Aec3Factory>())
                   .Create();
    if (!apm) return 0;
    webrtc::AudioProcessing::Config config;
    config.echo_canceller.enabled = true;
    config.echo_canceller.mobile_mode = false;
    config.high_pass_filter.enabled = true;
    config.noise_suppression.enabled = noiseSuppression;
    config.noise_suppression.level =
        webrtc::AudioProcessing::Config::NoiseSuppression::kModerate;
    // The wake word and the provider both want the level as it is.
    config.gain_controller1.enabled = false;
    config.gain_controller2.enabled = false;
    apm->ApplyConfig(config);
    auto* echo = new Echo{apm, webrtc::StreamConfig(captureRate, 1),
                          webrtc::StreamConfig(renderRate, 1), {}};
#ifdef KIOSK_ECHO_PROTOTYPE
    if ((intercom || (realtime && kPrototypeRealtime)) && captureRate == 16000 && renderRate == 16000) {
        echo->prototype = std::make_unique<kiosk::EchoPrototype>();
        __android_log_print(ANDROID_LOG_INFO, kTag,
                            "experimental kiosk echo subtraction enabled, latency 8 ms");
    }
#endif
    __android_log_print(ANDROID_LOG_INFO, kTag,
                        "started (capture %d Hz, reference %d Hz, ns %s, mode %s)",
                        captureRate, renderRate, noiseSuppression ? "on" : "off",
                        intercom ? "intercom" : (realtime ? "realtime" : "default"));
    return reinterpret_cast<jlong>(echo);
}

// The prototype build bypasses the extra realtime output gate.
extern "C" JNIEXPORT jboolean JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativePrototypeAvailable(JNIEnv*, jclass, jboolean realtime) {
#ifdef KIOSK_ECHO_PROTOTYPE
    return (!realtime || kPrototypeRealtime) ? JNI_TRUE : JNI_FALSE;
#else
    return JNI_FALSE;
#endif
}

// One 10 ms frame of what the speaker played, PCM16 at the reference rate.
extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeRender(
    JNIEnv* env, jclass, jlong handle, jbyteArray pcm, jint offset) {
    auto* echo = from(handle);
    const size_t frames = echo->render.num_frames();
    int16_t block[480];
    if (frames > sizeof(block) / sizeof(block[0])) return;
    env->GetByteArrayRegion(pcm, offset, static_cast<jsize>(frames * 2),
                            reinterpret_cast<jbyte*>(block));
    std::lock_guard<std::mutex> guard(echo->lock);
#ifdef KIOSK_ECHO_PROTOTYPE
    if (echo->prototype) {
        for (size_t i = 0; i < frames; ++i) echo->reference[i] = block[i] / 32768.f;
        return;
    }
#endif
    echo->apm->ProcessReverseStream(block, echo->render, echo->render, block);
}

// One 10 ms frame of the microphone, PCM16 at the capture rate, cleaned in
// place.
extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeCapture(
    JNIEnv* env, jclass, jlong handle, jbyteArray pcm, jint offset) {
    auto* echo = from(handle);
    const size_t frames = echo->capture.num_frames();
    int16_t block[480];
    if (frames > sizeof(block) / sizeof(block[0])) return;
    env->GetByteArrayRegion(pcm, offset, static_cast<jsize>(frames * 2),
                            reinterpret_cast<jbyte*>(block));
    {
        std::lock_guard<std::mutex> guard(echo->lock);
#ifdef KIOSK_ECHO_PROTOTYPE
        if (echo->prototype) {
            float microphone[160], output[160];
            for (size_t i = 0; i < frames; ++i) microphone[i] = block[i] / 32768.f;
            echo->prototype->Process(echo->reference, microphone, output, frames);
            for (size_t i = 0; i < frames; ++i)
                block[i] = static_cast<int16_t>(std::clamp(std::round(output[i] * 32768.f), -32768.f, 32767.f));
        } else
#endif
        {
        echo->apm->set_stream_delay_ms(0);
        echo->apm->ProcessStream(block, echo->capture, echo->capture, block);
        }
    }
    env->SetByteArrayRegion(pcm, offset, static_cast<jsize>(frames * 2),
                            reinterpret_cast<const jbyte*>(block));
}

// [echo return loss enhancement dB, delay ms, residual echo likelihood],
// NaN where the module has no figure yet.
extern "C" JNIEXPORT jdoubleArray JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeStats(JNIEnv* env, jclass, jlong handle) {
    auto* echo = from(handle);
    webrtc::AudioProcessingStats stats;
    {
        std::lock_guard<std::mutex> guard(echo->lock);
        stats = echo->apm->GetStatistics();
    }
    const double nan = __builtin_nan("");
    jdouble values[3] = {
        stats.echo_return_loss_enhancement.value_or(nan),
        stats.delay_ms ? static_cast<double>(*stats.delay_ms) : nan,
        stats.residual_echo_likelihood.value_or(nan),
    };
    jdoubleArray out = env->NewDoubleArray(3);
    env->SetDoubleArrayRegion(out, 0, 3, values);
    return out;
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeDestroy(JNIEnv*, jclass, jlong handle) {
    delete from(handle);
}

#ifdef KIOSK_LOCALVQE
// ── LocalVQE (GTCRN-AEC) ────────────────────────────────────────────────────
// The neural canceller works on 256-sample hops (16 ms) and its output trails
// its input by one hop; SoftwareEcho hands over 160-sample frames. Every
// frame therefore comes back kLatency samples late, the smallest fixed delay
// at which a processed sample is always ready: with 160-sample frames a hop
// completes up to 224 samples after the frame that needs it, plus the hop of
// algorithmic delay. Idle frames, while nothing plays, run through the same
// delay as they are, so switching between the two never repeats or drops
// audio.
#include "localvqe_api.h"
#include <sys/auxv.h>
#include <thread>
#include <vector>

namespace {

constexpr int kFrame = 160;
constexpr int kHop = 256;
constexpr int kLatency = 480;          // 3 frames, 30 ms
constexpr int kRing = 4096;            // power of two, well over kLatency + kHop

struct Vqe {
    localvqe_ctx_t ctx = 0;
    std::mutex lock;
    int16_t raw[kRing]{};              // the microphone by absolute sample index
    int16_t clean[kRing]{};            // the canceller's output, same index
    int64_t received = 0;              // microphone samples in
    int64_t cleanFrom = 0, cleanTo = 0;  // [from, to): processed samples available
    bool working = false;
    bool resumed = false;              // a session started since the last gap
    int64_t hopStart = 0;              // index of the first sample of the pending hop
    int pending = 0;                   // samples gathered for it
    int64_t hops = 0;                  // hops run in this session
    int16_t micHop[kHop]{}, refHop[kHop]{}, outHop[kHop]{};
    int16_t ref[kFrame]{};             // the reference frame of the next capture
    bool haveRef = false;
};

Vqe* vqe(jlong handle) { return reinterpret_cast<Vqe*>(handle); }

// Push one microphone frame, run a hop when one is complete (while working),
// and write the frame kLatency samples back into block.
void vqeFrame(Vqe* v, int16_t* block, bool work) {
    const int64_t at = v->received;
    for (int i = 0; i < kFrame; ++i) v->raw[(at + i) & (kRing - 1)] = block[i];
    v->received += kFrame;
    if (work && !v->working) {
        // A session starts here: the hop starts with this frame, and the
        // canceller drops the audio of the last session but keeps the room.
        if (v->resumed) localvqe_resume(v->ctx);
        v->resumed = true;
        v->working = true;
        v->hopStart = at;
        v->pending = 0;
        v->hops = 0;
    } else if (!work) {
        v->working = false;
        v->pending = 0;
    }
    if (v->working) {
        for (int i = 0; i < kFrame; ++i) {
            v->micHop[v->pending] = block[i];
            v->refHop[v->pending] = v->haveRef ? v->ref[i] : 0;
            if (++v->pending == kHop) {
                localvqe_process_frame_s16(v->ctx, v->micHop, v->refHop, kHop, v->outHop);
                // A hop's output is the hop before it. The session's first
                // hop would give the 256 samples before the session, which
                // the canceller never saw: the clean range starts after it.
                if (v->hops++ == 0) {
                    v->cleanFrom = v->cleanTo = v->hopStart;
                } else {
                    const int64_t first = v->hopStart - kHop;
                    for (int j = 0; j < kHop; ++j) v->clean[(first + j) & (kRing - 1)] = v->outHop[j];
                    v->cleanTo = v->hopStart;
                }
                v->hopStart += kHop;
                v->pending = 0;
            }
        }
    }
    v->haveRef = false;
    const int64_t out = at - kLatency;
    for (int i = 0; i < kFrame; ++i) {
        const int64_t n = out + i;
        if (n < 0) { block[i] = 0; continue; }
        block[i] = (n >= v->cleanFrom && n < v->cleanTo) ? v->clean[n & (kRing - 1)] : v->raw[n & (kRing - 1)];
    }
}

}  // namespace

// Whether this CPU is eligible to try LocalVQE's 200K echo-only model:
// 64-bit ABIs run it on 1 thread (0.69 ms/hop on Cortex-A710, 1.83 ms on A76,
// 5.70 ms on A55), and quad-core 32-bit ARMv7 with NEON + VFPv4 runs it across
// 2 symmetric threads (7.7 ms/hop on 1.3 GHz Cortex-A53). SoftwareEcho also
// benchmarks it on first load and falls back to 49K if too slow.
extern "C" JNIEXPORT jboolean JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqePrefer200K(JNIEnv*, jclass) {
#if defined(__aarch64__) || defined(__x86_64__)
    return JNI_TRUE;
#elif defined(__arm__)
    const unsigned long hw = getauxval(AT_HWCAP);
    constexpr unsigned long kNeon = 1UL << 12, kVfpv4 = 1UL << 16;
    if (!((hw & kNeon) && (hw & kVfpv4))) return JNI_FALSE;
    return std::thread::hardware_concurrency() >= 4 ? JNI_TRUE : JNI_FALSE;
#else
    return JNI_FALSE;
#endif
}

// Whether this CPU can run the canceller: 32-bit ARM needs VFPv4 (the build
// uses its fused multiply-add for ggml's NEON path).
extern "C" JNIEXPORT jboolean JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeSupported(JNIEnv*, jclass) {
#if defined(__arm__)
    const unsigned long hw = getauxval(AT_HWCAP);
    constexpr unsigned long kNeon = 1UL << 12, kVfpv4 = 1UL << 16;
    return ((hw & kNeon) && (hw & kVfpv4)) ? JNI_TRUE : JNI_FALSE;
#else
    return JNI_TRUE;
#endif
}

extern "C" JNIEXPORT jlong JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeCreate(JNIEnv* env, jclass, jstring modelPath) {
    const char* path = env->GetStringUTFChars(modelPath, nullptr);
    int threads = 1;
#if defined(__arm__)
    if (path && std::strstr(path, "200K") != nullptr && std::thread::hardware_concurrency() >= 4) {
        threads = 2;
    }
#endif
    localvqe_options_t o = localvqe_options_new();
    localvqe_options_set_model_path(o, path);
    localvqe_options_set_threads(o, threads);
    localvqe_ctx_t ctx = localvqe_new_with_options(o);
    localvqe_options_free(o);
    env->ReleaseStringUTFChars(modelPath, path);
    if (!ctx) {
        __android_log_print(ANDROID_LOG_WARN, kTag, "LocalVQE did not load");
        return 0;
    }
    if (localvqe_sample_rate(ctx) != 16000 || localvqe_hop_length(ctx) != kHop) {
        __android_log_print(ANDROID_LOG_WARN, kTag, "LocalVQE model has an unexpected rate or hop");
        localvqe_free(ctx);
        return 0;
    }
    auto* v = new Vqe();
    v->ctx = ctx;
    __android_log_print(ANDROID_LOG_INFO, kTag, "started LocalVQE (16000 Hz, hop %d, threads %d, latency %d ms)",
                        kHop, threads, kLatency / 16);
    return reinterpret_cast<jlong>(v);
}

extern "C" JNIEXPORT jint JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeLatencyFrames(JNIEnv*, jclass) {
    return kLatency / kFrame;
}

// Micro-benchmark 9 hops (after 3 warmup hops) on a newly created canceller
// and reset its state before returning the lower-tertile hop time in us
// (reflects CPU speed without being skewed by a single startup preemption).
extern "C" JNIEXPORT jint JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeBenchHopUs(JNIEnv*, jclass, jlong handle) {
    auto* v = vqe(handle);
    std::lock_guard<std::mutex> guard(v->lock);
    float mic[kHop] = {}, ref[kHop] = {}, out[kHop] = {};
    for (int i = 0; i < kHop; ++i) {
        ref[i] = 0.05f * std::sin(i * 0.1f);
        mic[i] = 0.04f * std::sin(i * 0.1f);
    }
    constexpr int kWarmup = 3, kRuns = 9;
    int64_t times[kRuns];
    for (int i = 0; i < kWarmup + kRuns; ++i) {
        auto t0 = std::chrono::steady_clock::now();
        localvqe_process_frame_f32(v->ctx, mic, ref, kHop, out);
        auto us = std::chrono::duration_cast<std::chrono::microseconds>(
                      std::chrono::steady_clock::now() - t0)
                      .count();
        if (i >= kWarmup) times[i - kWarmup] = us;
    }
    localvqe_reset(v->ctx);
    std::sort(times, times + kRuns);
    return static_cast<jint>(times[kRuns / 3]);
}

// One 10 ms reference frame for the next capture frame.
extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeRender(
    JNIEnv* env, jclass, jlong handle, jbyteArray pcm, jint offset) {
    auto* v = vqe(handle);
    std::lock_guard<std::mutex> guard(v->lock);
    env->GetByteArrayRegion(pcm, offset, kFrame * 2, reinterpret_cast<jbyte*>(v->ref));
    v->haveRef = true;
}

// One 10 ms microphone frame, replaced by the frame kLatency earlier:
// cleaned when [work] (something plays), as it was otherwise.
extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeCapture(
    JNIEnv* env, jclass, jlong handle, jbyteArray pcm, jint offset, jboolean work) {
    auto* v = vqe(handle);
    int16_t block[kFrame];
    env->GetByteArrayRegion(pcm, offset, kFrame * 2, reinterpret_cast<jbyte*>(block));
    {
        std::lock_guard<std::mutex> guard(v->lock);
        vqeFrame(v, block, work == JNI_TRUE);
    }
    env->SetByteArrayRegion(pcm, offset, kFrame * 2, reinterpret_cast<const jbyte*>(block));
}

// Idle capture batch: shift [frames] 10 ms microphone frames through the
// canceller's kLatency delay in one JNI call and one lock acquisition,
// writing each incoming frame's mean |sample| into [inMeanAbs] and each
// delayed outgoing frame's mean square (0..1) into [outMeanSq].
extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeIdleChunk(
    JNIEnv* env, jclass, jlong handle, jbyteArray pcm, jint frames,
    jintArray inMeanAbs, jdoubleArray outMeanSq) {
    if (frames <= 0) return;
    auto* v = vqe(handle);
    constexpr int kBatch = 16;
    int16_t buf[kBatch * kFrame];
    jint absBuf[kBatch];
    jdouble sqBuf[kBatch];
    constexpr double kSqScale = 1.0 / (static_cast<double>(kFrame) * 32768.0 * 32768.0);
    int done = 0;
    while (done < frames) {
        const int n = (frames - done < kBatch) ? (frames - done) : kBatch;
        env->GetByteArrayRegion(
            pcm, done * kFrame * 2, n * kFrame * 2, reinterpret_cast<jbyte*>(buf));
        {
            std::lock_guard<std::mutex> guard(v->lock);
            for (int f = 0; f < n; ++f) {
                int16_t* block = buf + f * kFrame;
                int32_t sumAbs = 0;
                for (int i = 0; i < kFrame; ++i) {
                    const int32_t s = block[i];
                    sumAbs += s < 0 ? -s : s;
                }
                absBuf[f] = sumAbs / kFrame;
                vqeFrame(v, block, false);
                int64_t sumSq = 0;
                for (int i = 0; i < kFrame; ++i) {
                    const int64_t s = block[i];
                    sumSq += s * s;
                }
                sqBuf[f] = static_cast<double>(sumSq) * kSqScale;
            }
        }
        env->SetByteArrayRegion(
            pcm, done * kFrame * 2, n * kFrame * 2, reinterpret_cast<const jbyte*>(buf));
        env->SetIntArrayRegion(inMeanAbs, done, n, absBuf);
        env->SetDoubleArrayRegion(outMeanSq, done, n, sqBuf);
        done += n;
    }
}

// The echo delay the canceller found in ms, NaN while it has none.
extern "C" JNIEXPORT jdouble JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeDelayMs(JNIEnv*, jclass, jlong handle) {
    auto* v = vqe(handle);
    std::lock_guard<std::mutex> guard(v->lock);
    const int d = localvqe_echo_delay(v->ctx);
    return d < 0 ? __builtin_nan("") : d / 16.0;
}

// The echo delay as the canceller has it now, into out: [the delay it applies
// in samples, how far the echo trails the reference in samples, 1 once the
// delay is kept, the windows of sound it rests on]. The first two are -1
// while it has no estimate.
extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeDelayInfo(JNIEnv* env, jclass, jlong handle, jintArray out) {
    auto* v = vqe(handle);
    jint info[4];
    {
        std::lock_guard<std::mutex> guard(v->lock);
        info[0] = localvqe_echo_delay(v->ctx);
        info[1] = localvqe_echo_lag(v->ctx);
        info[2] = localvqe_echo_delay_locked(v->ctx);
        info[3] = localvqe_echo_delay_windows(v->ctx);
    }
    env->SetIntArrayRegion(out, 0, 4, info);
}

// The output moved to another device: the canceller finds the echo delay
// again and keeps what it learned otherwise.
extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeRelock(JNIEnv*, jclass, jlong handle) {
    auto* v = vqe(handle);
    std::lock_guard<std::mutex> guard(v->lock);
    localvqe_relock(v->ctx);
}

// Seed the bulk echo delay (samples at 16 kHz) from a previous capture on the
// same output device, without locking it so GCC still verifies over 10 windows.
extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeSeedDelay(JNIEnv*, jclass, jlong handle, jint delaySamples) {
    auto* v = vqe(handle);
    std::lock_guard<std::mutex> guard(v->lock);
    localvqe_seed_delay(v->ctx, delaySamples);
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeDestroy(JNIEnv*, jclass, jlong handle) {
    auto* v = vqe(handle);
    if (!v) return;
    localvqe_free(v->ctx);
    delete v;
}
#endif  // KIOSK_LOCALVQE

// A second module with only the noise suppressor on, over every capture
// frame whether or not anything plays: a microphone's hiss is there all
// the time, and the canceller's module only runs while there is an echo.
extern "C" JNIEXPORT jlong JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeNsCreate(JNIEnv*, jclass, jint rate) {
    auto apm = webrtc::AudioProcessingBuilder().Create();
    if (!apm) return 0;
    webrtc::AudioProcessing::Config config;
    config.noise_suppression.enabled = true;
    // Moderate takes an Echo Show 8's hiss out of an intercom call and
    // leaves the room (an air conditioner's hum) as it is. High did the
    // same for the hiss, and Low was never needed.
    config.noise_suppression.level =
        webrtc::AudioProcessing::Config::NoiseSuppression::kModerate;
    config.gain_controller1.enabled = false;
    config.gain_controller2.enabled = false;
    apm->ApplyConfig(config);
    auto* echo = new Echo{apm, webrtc::StreamConfig(rate, 1), webrtc::StreamConfig(rate, 1), {}};
    __android_log_print(ANDROID_LOG_INFO, kTag, "noise suppression started (%d Hz)", rate);
    return reinterpret_cast<jlong>(echo);
}

// One 10 ms frame of the microphone, PCM16, suppressed in place.
extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeNsProcess(
    JNIEnv* env, jclass, jlong handle, jbyteArray pcm, jint offset) {
    auto* echo = from(handle);
    const size_t frames = echo->capture.num_frames();
    int16_t block[480];
    if (frames > sizeof(block) / sizeof(block[0])) return;
    env->GetByteArrayRegion(pcm, offset, static_cast<jsize>(frames * 2),
                            reinterpret_cast<jbyte*>(block));
    {
        std::lock_guard<std::mutex> guard(echo->lock);
        echo->apm->ProcessStream(block, echo->capture, echo->capture, block);
    }
    env->SetByteArrayRegion(pcm, offset, static_cast<jsize>(frames * 2),
                            reinterpret_cast<const jbyte*>(block));
}
