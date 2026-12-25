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
#include <vector>
#if defined(__ARM_NEON) || defined(__aarch64__)
#include <arm_neon.h>
#endif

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
// its input by one hop while SoftwareEcho hands over 160-sample frames. It
// also reads the microphone kCausalLead samples (20 ms) behind the playback
// reference so devices with a tiny physical DMA echo lag (6 to 8 ms on direct
// tinyalsa Echo HALs) still have 20 ms of causal margin against clock jitter
// and AudioTrack reuse shifts. Every frame therefore comes back kLatency
// samples late (480 samples for hop framing and overlap plus kCausalLead).
// Idle frames while nothing plays run through the same delay as they are so
// switching between the two never repeats or drops audio.
#include "localvqe_api.h"
#include <sys/auxv.h>
#include <thread>
#include <vector>

namespace {

constexpr int kFrame = 160;
constexpr int kHop = 256;
constexpr int kCausalLead = 320;       // 2 frames, 20 ms causal margin
constexpr int kLatency = 480 + kCausalLead;  // 5 frames, 50 ms
constexpr int kRing = 4096;            // power of two, well over kLatency + kHop

struct Vqe {
    localvqe_ctx_t ctx = 0;
    std::mutex lock;
    int16_t raw[kRing]{};              // the microphone by absolute sample index
    int16_t clean[kRing]{};            // Human-Ear canceller output, same index
    int16_t cleanAsr[kRing]{};         // ASR and wake-word canceller output, same index
    int64_t received = 0;              // microphone samples in
    int64_t cleanFrom = 0, cleanTo = 0;  // [from, to): processed samples available
    bool working = false;
    bool resumed = false;              // a session started since the last gap
    int64_t hopStart = 0;              // index of the first sample of the pending hop
    int pending = 0;                   // samples gathered for it
    int64_t hops = 0;                  // hops run in this session
    int16_t micHop[kHop]{}, refHop[kHop]{}, outHop[kHop]{}, outAsrHop[kHop]{};
    int16_t ref[kFrame]{};             // the reference frame of the next capture
    bool haveRef = false;
};

Vqe* vqe(jlong handle) { return reinterpret_cast<Vqe*>(handle); }

int physicalEchoLag(localvqe_ctx_t ctx) {
    const int lag = localvqe_echo_lag(ctx);
    if (lag < 0) return -1;
    return lag > kCausalLead ? lag - kCausalLead : 0;
}

// Push one microphone frame, run a hop when one is complete (while working)
// and write the frame kLatency samples back into block (Human-Ear tap) and
// optional asrBlock (ASR and wake-word tap).
void vqeFrame(Vqe* v, int16_t* block, int16_t* asrBlock, bool work) {
    const int64_t at = v->received;
    for (int i = 0; i < kFrame; ++i) v->raw[(at + i) & (kRing - 1)] = block[i];
    v->received += kFrame;
    if (work && !v->working) {
        // A session starts here: the hop starts kCausalLead samples back so
        // the reference leads the microphone by 20 ms inside the canceller.
        if (v->resumed) localvqe_resume(v->ctx);
        v->resumed = true;
        v->working = true;
        v->hopStart = at - kCausalLead;
        v->pending = 0;
        v->hops = 0;
    } else if (!work) {
        v->working = false;
        v->pending = 0;
    }
    if (v->working) {
        for (int i = 0; i < kFrame; ++i) {
            const int64_t micIdx = at - kCausalLead + i;
            v->micHop[v->pending] = micIdx >= 0 ? v->raw[micIdx & (kRing - 1)] : 0;
            v->refHop[v->pending] = v->haveRef ? v->ref[i] : 0;
            if (++v->pending == kHop) {
                if (asrBlock != nullptr) {
                    localvqe_process_frame_dual_s16(
                        v->ctx, v->micHop, v->refHop, kHop, v->outHop, v->outAsrHop);
                } else {
                    localvqe_process_frame_s16(
                        v->ctx, v->micHop, v->refHop, kHop, v->outHop);
                }
                // A hop's output is the hop before it. The session's first
                // hop would give the 256 samples before the session, which
                // the canceller never saw: the clean range starts after it.
                if (v->hops++ == 0) {
                    v->cleanFrom = v->cleanTo = v->hopStart;
                } else {
                    const int64_t first = v->hopStart - kHop;
                    for (int j = 0; j < kHop; ++j) {
                        const int idx = (first + j) & (kRing - 1);
                        v->clean[idx] = v->outHop[j];
                        v->cleanAsr[idx] = (asrBlock != nullptr) ? v->outAsrHop[j] : v->outHop[j];
                    }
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
        if (n < 0) {
            block[i] = 0;
            if (asrBlock != nullptr) asrBlock[i] = 0;
            continue;
        }
        const int idx = n & (kRing - 1);
        const bool inClean = (n >= v->cleanFrom && n < v->cleanTo);
        block[i] = inClean ? v->clean[idx] : v->raw[idx];
        if (asrBlock != nullptr) {
            asrBlock[i] = inClean ? v->cleanAsr[idx] : v->raw[idx];
        }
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
        vqeFrame(v, block, nullptr, work == JNI_TRUE);
    }
    env->SetByteArrayRegion(pcm, offset, kFrame * 2, reinterpret_cast<const jbyte*>(block));
}

// Idle capture batch: shift [frames] 10 ms microphone frames through the
// canceller's kLatency delay in one JNI call and one lock acquisition,
// writing each incoming frame's mean |sample| into [inMeanAbs] and each
// delayed outgoing frame's mean square (0..1) into [outMeanSq].
extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeIdleChunk(
    JNIEnv* env, jclass, jlong handle, jbyteArray pcm, jbyteArray asrPcm, jint frames,
    jintArray inMeanAbs, jdoubleArray outMeanSq) {
    if (frames <= 0) return;
    auto* v = vqe(handle);
    const bool wantAsr = (asrPcm != nullptr);
    const bool sameOut = wantAsr && (env->IsSameObject(pcm, asrPcm) == JNI_TRUE);
    constexpr int kBatch = 16;
    int16_t buf[kBatch * kFrame];
    int16_t asrBuf[kBatch * kFrame];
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
                int16_t* asrBlock = wantAsr ? (asrBuf + f * kFrame) : nullptr;
                int32_t sumAbs = 0;
                for (int i = 0; i < kFrame; ++i) {
                    const int32_t s = block[i];
                    sumAbs += s < 0 ? -s : s;
                }
                absBuf[f] = sumAbs / kFrame;
                vqeFrame(v, block, asrBlock, false);
                int64_t sumSq = 0;
                for (int i = 0; i < kFrame; ++i) {
                    const int64_t s = block[i];
                    sumSq += s * s;
                }
                sqBuf[f] = static_cast<double>(sumSq) * kSqScale;
            }
        }
        env->SetByteArrayRegion(
            pcm, done * kFrame * 2, n * kFrame * 2,
            reinterpret_cast<const jbyte*>(sameOut ? asrBuf : buf));
        if (wantAsr && !sameOut) {
            env->SetByteArrayRegion(
                asrPcm, done * kFrame * 2, n * kFrame * 2,
                reinterpret_cast<const jbyte*>(asrBuf));
        }
        env->SetIntArrayRegion(inMeanAbs, done, n, absBuf);
        env->SetDoubleArrayRegion(outMeanSq, done, n, sqBuf);
        done += n;
    }
}

// Active capture batch: feed [frames] 10 ms reference frames and clean [frames]
// 10 ms microphone frames in one JNI call and one lock acquisition, writing
// per-frame raw mic mean |sample| into [inMeanAbs], reference mean |sample|
// into [refMeanAbs], Human-Ear cleaned mean |sample| into [outMeanAbs],
// Human-Ear cleaned mean square (0..1) into [outMeanSq] and the current delay
// snapshot into [delayOut]. When [asrPcm] equals [pcm], the ASR tap is written
// back to [pcm]; when [asrPcm] is a distinct array, [pcm] receives the
// Human-Ear tap and [asrPcm] receives the ASR tap.
extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeActiveChunk(
    JNIEnv* env, jclass, jlong handle, jbyteArray pcm, jbyteArray asrPcm,
    jshortArray refPcm, jint frames,
    jintArray inMeanAbs, jintArray refMeanAbs, jintArray outMeanAbs,
    jdoubleArray outMeanSq, jintArray delayOut) {
    if (frames <= 0) return;
    auto* v = vqe(handle);
    const bool wantAsr = (asrPcm != nullptr);
    const bool sameOut = wantAsr && (env->IsSameObject(pcm, asrPcm) == JNI_TRUE);
    constexpr int kBatch = 16;
    int16_t buf[kBatch * kFrame];
    int16_t asrBuf[kBatch * kFrame];
    int16_t refBuf[kBatch * kFrame];
    jint heardBuf[kBatch];
    jint playedBuf[kBatch];
    jint leftBuf[kBatch];
    jdouble sqBuf[kBatch];
    jint info[4] = {-1, -1, 0, 0};
    constexpr double kSqScale = 1.0 / (static_cast<double>(kFrame) * 32768.0 * 32768.0);

    std::lock_guard<std::mutex> guard(v->lock);
    int done = 0;
    while (done < frames) {
        const int n = (frames - done < kBatch) ? (frames - done) : kBatch;
        env->GetByteArrayRegion(
            pcm, done * kFrame * 2, n * kFrame * 2, reinterpret_cast<jbyte*>(buf));
        env->GetShortArrayRegion(
            refPcm, done * kFrame, n * kFrame, reinterpret_cast<jshort*>(refBuf));
        for (int f = 0; f < n; ++f) {
            int16_t* block = buf + f * kFrame;
            int16_t* asrBlock = wantAsr ? (asrBuf + f * kFrame) : nullptr;
            const int16_t* refBlock = refBuf + f * kFrame;
            int32_t sumHeard = 0;
            int32_t sumPlayed = 0;
            for (int i = 0; i < kFrame; ++i) {
                const int32_t m = block[i];
                const int32_t r = refBlock[i];
                sumHeard += m < 0 ? -m : m;
                sumPlayed += r < 0 ? -r : r;
            }
            heardBuf[f] = sumHeard / kFrame;
            playedBuf[f] = sumPlayed / kFrame;
            std::memcpy(v->ref, refBlock, kFrame * sizeof(int16_t));
            v->haveRef = true;
            vqeFrame(v, block, asrBlock, true);
            int32_t sumLeft = 0;
            int64_t sumSq = 0;
            for (int i = 0; i < kFrame; ++i) {
                const int32_t s = block[i];
                sumLeft += s < 0 ? -s : s;
                sumSq += static_cast<int64_t>(s) * s;
            }
            leftBuf[f] = sumLeft / kFrame;
            sqBuf[f] = static_cast<double>(sumSq) * kSqScale;
        }
        env->SetByteArrayRegion(
            pcm, done * kFrame * 2, n * kFrame * 2,
            reinterpret_cast<const jbyte*>(sameOut ? asrBuf : buf));
        if (wantAsr && !sameOut) {
            env->SetByteArrayRegion(
                asrPcm, done * kFrame * 2, n * kFrame * 2,
                reinterpret_cast<const jbyte*>(asrBuf));
        }
        env->SetIntArrayRegion(inMeanAbs, done, n, heardBuf);
        env->SetIntArrayRegion(refMeanAbs, done, n, playedBuf);
        env->SetIntArrayRegion(outMeanAbs, done, n, leftBuf);
        env->SetDoubleArrayRegion(outMeanSq, done, n, sqBuf);
        done += n;
    }
    info[0] = localvqe_echo_delay(v->ctx);
    info[1] = physicalEchoLag(v->ctx);
    info[2] = localvqe_echo_delay_locked(v->ctx);
    info[3] = localvqe_echo_delay_windows(v->ctx);
    env->SetIntArrayRegion(delayOut, 0, 4, info);
}

// The echo delay the canceller found in ms, NaN while it has none.
// Prefers the measured physical echo lag over the pre-filter bulk shift,
// which clamps to 0 ms whenever the echo trails the reference by < 24 ms.
extern "C" JNIEXPORT jdouble JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeDelayMs(JNIEnv*, jclass, jlong handle) {
    auto* v = vqe(handle);
    std::lock_guard<std::mutex> guard(v->lock);
    const int lag = physicalEchoLag(v->ctx);
    if (lag >= 0) return lag / 16.0;
    const int d = localvqe_echo_delay(v->ctx);
    return d < 0 ? __builtin_nan("") : (d > kCausalLead ? d - kCausalLead : 0) / 16.0;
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
        info[1] = physicalEchoLag(v->ctx);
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

// ── Native Reference Downmix + 16 kHz FIR Resampler ─────────────────────────
// Replaces per-write Kotlin FloatArray allocations, ByteBuffer getter loops and
// modulo-wrapped scalar FIR taps on Sendspin's SsSync thread with a zero-alloc
// NEON downmix + double-mirrored contiguous FIR into PresentedQueue's ring.
namespace {

struct NativeResampler {
    int from = 48000;
    int to = 16000;
    double step = 3.0;
    double position = 0.0;
    float last = 0.0f;
    int tapsCount = 1;
    std::vector<float> coeffs;  // symmetric Hamming-windowed sinc taps
    std::vector<float> delay;   // double-mirrored ring of size 2 * tapsCount
    int delayAt = 0;

    NativeResampler(int fromRate, int toRate)
        : from(fromRate), to(toRate), step(static_cast<double>(fromRate) / toRate) {
        if (fromRate > toRate) {
            int count = static_cast<int>(std::lround(21.0 * fromRate / toRate));
            if (count < 3) count = 3;
            count |= 1;
            tapsCount = count;
            const int middle = (count - 1) / 2;
            const double cutoff = 0.4375 * toRate / fromRate;
            std::vector<double> raw(count);
            double sum = 0.0;
            for (int i = 0; i < count; ++i) {
                const int k = i - middle;
                const double sinc = (k == 0)
                    ? (2.0 * cutoff)
                    : (std::sin(2.0 * M_PI * cutoff * k) / (M_PI * k));
                const double w = 0.54 - 0.46 * std::cos(2.0 * M_PI * i / (count - 1));
                raw[i] = sinc * w;
                sum += raw[i];
            }
            coeffs.resize(count);
            for (int i = 0; i < count; ++i) {
                coeffs[i] = static_cast<float>(raw[i] / sum);
            }
        } else {
            tapsCount = 1;
            coeffs.assign(1, 1.0f);
        }
        delay.assign(static_cast<size_t>(tapsCount) * 2, 0.0f);
    }

    void reset() {
        position = 0.0;
        last = 0.0f;
        std::fill(delay.begin(), delay.end(), 0.0f);
        delayAt = 0;
    }

    inline void pushSample(float s) {
        delay[delayAt] = s;
        delay[delayAt + tapsCount] = s;
        if (++delayAt == tapsCount) delayAt = 0;
    }

    inline float dotProduct() const {
        const float* __restrict h = delay.data() + delayAt;
        const float* __restrict c = coeffs.data();
        const int n = tapsCount;
        int i = 0;
        float sum = 0.0f;
#if defined(__ARM_NEON) || defined(__aarch64__)
        float32x4_t acc0 = vdupq_n_f32(0.0f);
        float32x4_t acc1 = vdupq_n_f32(0.0f);
        for (; i + 8 <= n; i += 8) {
            acc0 = vmlaq_f32(acc0, vld1q_f32(c + i), vld1q_f32(h + i));
            acc1 = vmlaq_f32(acc1, vld1q_f32(c + i + 4), vld1q_f32(h + i + 4));
        }
        acc0 = vaddq_f32(acc0, acc1);
        for (; i + 4 <= n; i += 4) {
            acc0 = vmlaq_f32(acc0, vld1q_f32(c + i), vld1q_f32(h + i));
        }
        float lanes[4];
        vst1q_f32(lanes, acc0);
        sum = (lanes[0] + lanes[1]) + (lanes[2] + lanes[3]);
#endif
        for (; i < n; ++i) {
            sum += c[i] * h[i];
        }
        return sum;
    }

    static inline int16_t floatToPcm16(float v) {
        const float clamped = v < -1.0f ? -1.0f : (v > 1.0f ? 1.0f : v);
        return static_cast<int16_t>(static_cast<int32_t>(clamped * 32767.0f));
    }

    // Downmix [n] frames of little-endian PCM16 or PCM32 into [mono].
    static void downmixFrames(
        const uint8_t* src, int n, int channels, int bytesPerSample, float* mono) {
        if (bytesPerSample == 2) {
            if (channels == 2) {
                int i = 0;
#if defined(__ARM_NEON) || defined(__aarch64__)
                if ((reinterpret_cast<uintptr_t>(src) & 1U) == 0U) {
                    const auto* s16 = reinterpret_cast<const int16_t*>(src);
                    const float32x4_t scale = vdupq_n_f32(1.0f / 65536.0f);
                    for (; i + 4 <= n; i += 4) {
                        const int16x8_t lr = vld1q_s16(s16 + i * 2);
                        const int32x4_t sum = vpaddlq_s16(lr);
                        vst1q_f32(mono + i, vmulq_f32(vcvtq_f32_s32(sum), scale));
                    }
                }
#endif
                for (; i < n; ++i) {
                    int16_t l, r;
                    std::memcpy(&l, src + i * 4, 2);
                    std::memcpy(&r, src + i * 4 + 2, 2);
                    mono[i] = (static_cast<int32_t>(l) + static_cast<int32_t>(r)) * (1.0f / 65536.0f);
                }
                return;
            }
            if (channels == 1) {
                int i = 0;
#if defined(__ARM_NEON) || defined(__aarch64__)
                if ((reinterpret_cast<uintptr_t>(src) & 1U) == 0U) {
                    const auto* s16 = reinterpret_cast<const int16_t*>(src);
                    const float32x4_t scale = vdupq_n_f32(1.0f / 32768.0f);
                    for (; i + 4 <= n; i += 4) {
                        const int16x4_t v = vld1_s16(s16 + i);
                        vst1q_f32(mono + i, vmulq_f32(vcvtq_f32_s32(vmovl_s16(v)), scale));
                    }
                }
#endif
                for (; i < n; ++i) {
                    int16_t s;
                    std::memcpy(&s, src + i * 2, 2);
                    mono[i] = s * (1.0f / 32768.0f);
                }
                return;
            }
            const float inv = 1.0f / (32768.0f * static_cast<float>(channels));
            for (int i = 0; i < n; ++i) {
                int32_t acc = 0;
                for (int c = 0; c < channels; ++c) {
                    int16_t s;
                    std::memcpy(&s, src + (i * channels + c) * 2, 2);
                    acc += s;
                }
                mono[i] = static_cast<float>(acc) * inv;
            }
            return;
        }

        // 32-bit signed LE Q31
        if (channels == 2) {
            int i = 0;
#if defined(__ARM_NEON) || defined(__aarch64__)
            if ((reinterpret_cast<uintptr_t>(src) & 3U) == 0U) {
                const auto* s32 = reinterpret_cast<const int32_t*>(src);
                const float32x4_t scale = vdupq_n_f32(1.0f / 4294967296.0f);
                for (; i + 4 <= n; i += 4) {
                    const int32x4x2_t lr = vld2q_s32(s32 + i * 2);
                    const float32x4_t sum =
                        vaddq_f32(vcvtq_f32_s32(lr.val[0]), vcvtq_f32_s32(lr.val[1]));
                    vst1q_f32(mono + i, vmulq_f32(sum, scale));
                }
            }
#endif
            for (; i < n; ++i) {
                int32_t l, r;
                std::memcpy(&l, src + i * 8, 4);
                std::memcpy(&r, src + i * 8 + 4, 4);
                mono[i] = (static_cast<float>(l) + static_cast<float>(r)) * (1.0f / 4294967296.0f);
            }
            return;
        }
        const float inv = 1.0f / (2147483648.0f * static_cast<float>(channels));
        for (int i = 0; i < n; ++i) {
            float acc = 0.0f;
            for (int c = 0; c < channels; ++c) {
                int32_t s;
                std::memcpy(&s, src + (i * channels + c) * 4, 4);
                acc += static_cast<float>(s);
            }
            mono[i] = acc * inv;
        }
    }

    // Stream [n] mono input samples through the resampler, writing PCM16 output
    // into [out] and returning the number of 16 kHz samples produced.
    int processBlock(const float* input, int n, int16_t* out) {
        if (n <= 0) return 0;
        int size = 0;
        if (from == to) {
            for (int i = 0; i < n; ++i) out[i] = floatToPcm16(input[i]);
            return n;
        }
        if (from < to) {
            while (position < n - 1) {
                const int i = static_cast<int>(std::floor(position));
                const float fraction = static_cast<float>(position - i);
                const float a = (i < 0) ? last : input[i];
                const float v = (fraction == 0.0f) ? a : (a + (input[i + 1] - a) * fraction);
                out[size++] = floatToPcm16(v);
                position += step;
            }
            position -= n;
            last = input[n - 1];
            return size;
        }
        int pushed = 0;
        int cachedIndex = -1;
        float cachedValue = 0.0f;
        auto sampleAt = [&](int index) -> float {
            if (index == cachedIndex) return cachedValue;
            while (pushed <= index) {
                pushSample(input[pushed++]);
            }
            cachedIndex = index;
            cachedValue = dotProduct();
            return cachedValue;
        };
        while (position < n - 1) {
            const int i = static_cast<int>(std::floor(position));
            const float fraction = static_cast<float>(position - i);
            const float a = (i < 0) ? last : sampleAt(i);
            const float v = (fraction == 0.0f) ? a : (a + (sampleAt(i + 1) - a) * fraction);
            out[size++] = floatToPcm16(v);
            position += step;
        }
        position -= n;
        if (position < 0.0) {
            last = sampleAt(n - 1);
        } else {
            while (pushed < n) {
                pushSample(input[pushed++]);
            }
        }
        return size;
    }
};

void writeToJavaRing(
    JNIEnv* env, jshortArray ring, int ringWriteAt, int ringCap,
    const int16_t* samples, int count) {
    if (count <= 0) return;
    const int first = std::min(count, ringCap - ringWriteAt);
    env->SetShortArrayRegion(
        ring, ringWriteAt, first, reinterpret_cast<const jshort*>(samples));
    if (first < count) {
        env->SetShortArrayRegion(
            ring, 0, count - first, reinterpret_cast<const jshort*>(samples + first));
    }
}

jint processRawPcmIntoRing(
    JNIEnv* env, NativeResampler* r, const uint8_t* base, int frames,
    int channels, int bytesPerSample, jshortArray ring, int ringWriteAt, int ringCap) {
    constexpr int kInChunk = 512;
    float mono[kInChunk];
    // Max output ratio is 16000 / 8000 = 2x (+2 boundary slack), at most 514 for >=16 kHz.
    const int maxOutPerChunk = static_cast<int>(kInChunk / r->step) + 4;
    int16_t stackOut[1032];
    std::vector<int16_t> heapOut;
    int16_t* outBuf = stackOut;
    if (maxOutPerChunk > 1032) {
        heapOut.resize(maxOutPerChunk);
        outBuf = heapOut.data();
    }
    const size_t frameBytes = static_cast<size_t>(channels) * static_cast<size_t>(bytesPerSample);
    int totalOut = 0;
    int done = 0;
    int writePos = ringWriteAt;
    while (done < frames) {
        const int n = std::min(kInChunk, frames - done);
        NativeResampler::downmixFrames(
            base + static_cast<size_t>(done) * frameBytes, n, channels, bytesPerSample, mono);
        const int produced = r->processBlock(mono, n, outBuf);
        if (produced > 0) {
            writeToJavaRing(env, ring, writePos, ringCap, outBuf, produced);
            writePos = (writePos + produced) % ringCap;
            totalOut += produced;
        }
        done += n;
    }
    return totalOut;
}

}  // namespace

extern "C" JNIEXPORT jlong JNICALL
Java_me_jxl_kiosk_1satellite_ReferenceResampler_nativeCreate(
    JNIEnv*, jclass, jint fromRate, jint toRate) {
    if (fromRate <= 0 || toRate <= 0) return 0;
    return reinterpret_cast<jlong>(new NativeResampler(fromRate, toRate));
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_ReferenceResampler_nativeReset(
    JNIEnv*, jclass, jlong handle) {
    if (handle != 0) reinterpret_cast<NativeResampler*>(handle)->reset();
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_ReferenceResampler_nativeDestroy(
    JNIEnv*, jclass, jlong handle) {
    delete reinterpret_cast<NativeResampler*>(handle);
}

extern "C" JNIEXPORT jint JNICALL
Java_me_jxl_kiosk_1satellite_ReferenceResampler_nativeMaxOutput(
    JNIEnv*, jclass, jlong handle, jint frames) {
    if (handle == 0 || frames <= 0) return 0;
    auto* r = reinterpret_cast<NativeResampler*>(handle);
    if (r->from == r->to) return frames;
    return static_cast<jint>((frames - r->position) / r->step) + 4;
}

extern "C" JNIEXPORT jint JNICALL
Java_me_jxl_kiosk_1satellite_ReferenceResampler_nativeProcessDirect(
    JNIEnv* env, jclass, jlong handle, jobject directBuf, jint byteOffset,
    jint frames, jint channels, jint bytesPerSample,
    jshortArray ring, jint ringWriteAt, jint ringCap) {
    if (handle == 0 || directBuf == nullptr || frames <= 0 || channels <= 0) return -1;
    // Android ART returns nullptr here for read-only direct ByteBuffers such as
    // Media3 TeeAudioProcessor's asReadOnlyBuffer(). Return -1 so the caller
    // takes the byteScratch or Kotlin fallback instead of dropping the audio.
    auto* addr = static_cast<const uint8_t*>(env->GetDirectBufferAddress(directBuf));
    const jlong cap = env->GetDirectBufferCapacity(directBuf);
    const jlong frameBytes = static_cast<jlong>(channels) * bytesPerSample;
    if (addr == nullptr || byteOffset < 0 || byteOffset + frames * frameBytes > cap) return -1;
    auto* r = reinterpret_cast<NativeResampler*>(handle);
    return processRawPcmIntoRing(
        env, r, addr + byteOffset, frames, channels, bytesPerSample, ring, ringWriteAt, ringCap);
}

extern "C" JNIEXPORT jint JNICALL
Java_me_jxl_kiosk_1satellite_ReferenceResampler_nativeProcessBytes(
    JNIEnv* env, jclass, jlong handle, jbyteArray pcmBytes, jint byteOffset,
    jint frames, jint channels, jint bytesPerSample,
    jshortArray ring, jint ringWriteAt, jint ringCap) {
    if (handle == 0 || pcmBytes == nullptr || frames <= 0 || channels <= 0) return -1;
    const jsize len = env->GetArrayLength(pcmBytes);
    const int frameBytes = channels * bytesPerSample;
    if (byteOffset < 0 || byteOffset + frames * frameBytes > len) return -1;
    auto* r = reinterpret_cast<NativeResampler*>(handle);
    constexpr int kByteChunkFrames = 512;
    uint8_t rawBuf[kByteChunkFrames * 8];
    const int chunkFrames = std::max(1, static_cast<int>(sizeof(rawBuf)) / frameBytes);
    float mono[kByteChunkFrames];
    const int maxOut = static_cast<int>(chunkFrames / r->step) + 4;
    int16_t stackOut[1032];
    std::vector<int16_t> heapOut;
    int16_t* outBuf = stackOut;
    if (maxOut > 1032) {
        heapOut.resize(maxOut);
        outBuf = heapOut.data();
    }
    int totalOut = 0;
    int done = 0;
    int writePos = ringWriteAt;
    while (done < frames) {
        const int n = std::min({kByteChunkFrames, chunkFrames, frames - done});
        env->GetByteArrayRegion(
            pcmBytes, byteOffset + done * frameBytes, n * frameBytes,
            reinterpret_cast<jbyte*>(rawBuf));
        NativeResampler::downmixFrames(rawBuf, n, channels, bytesPerSample, mono);
        const int produced = r->processBlock(mono, n, outBuf);
        if (produced > 0) {
            writeToJavaRing(env, ring, writePos, ringCap, outBuf, produced);
            writePos = (writePos + produced) % ringCap;
            totalOut += produced;
        }
        done += n;
    }
    return totalOut;
}
