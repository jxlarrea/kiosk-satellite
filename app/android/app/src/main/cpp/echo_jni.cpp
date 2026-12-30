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

#ifdef KIOSK_KS_AEC
// KS-AEC hybrid adaptive DSP and INT8 neural echo canceller.
// Processes native 160-sample (10 ms) hops at 16 kHz and trails by one 10 ms
// STFT overlap-add hop plus kCausalLead (20 ms) so devices with tiny physical
// DMA echo lags (6 to 8 ms on direct tinyalsa Echo HALs) keep 20 ms of causal
// margin against clock jitter and AudioTrack reuse shifts. Every capture frame
// therefore returns kLatency = 480 samples (30 ms) later, both active and idle,
// so transitions between silence and playback never drop or repeat samples.
#include "ks_aec_api.h"
#include <sys/auxv.h>
#include <thread>
#include <unistd.h>
#include <vector>

namespace {

constexpr int kFrame = 160;
constexpr int kCausalLead = 320;              // 2 frames, 20 ms causal margin
constexpr int kLatency = kFrame + kCausalLead;  // 3 frames, 30 ms total latency
constexpr int kRing = 4096;                   // power of two, well over kLatency + kFrame

struct Vqe {
    ks_aec_ctx_t* ctx = nullptr;
    std::mutex lock;
    int16_t raw[kRing]{};
    int16_t clean[kRing]{};
    int16_t cleanAsr[kRing]{};
    int64_t received = 0;
    int64_t cleanFrom = 0, cleanTo = 0;
    bool working = false;
    bool resumed = false;
    int64_t hops = 0;
    int16_t micFrame[kFrame]{}, refFrame[kFrame]{}, outHuman[kFrame]{}, outAsr[kFrame]{};
    int16_t ref[kFrame]{};
    bool haveRef = false;
};

Vqe* vqe(jlong handle) { return reinterpret_cast<Vqe*>(handle); }

void fillDelayInfo(const ks_aec_ctx_t* ctx, jint out[4]) {
    int32_t rawInfo[4] = {-1, -1, 0, 0};
    ks_aec_delay_info(ctx, rawInfo);
    out[0] = rawInfo[0];
    if (rawInfo[1] < 0) {
        out[1] = -1;
    } else {
        out[1] = rawInfo[1] > kCausalLead ? (rawInfo[1] - kCausalLead) : 0;
    }
    out[2] = rawInfo[2];
    out[3] = rawInfo[3];
}

void vqeFrame(Vqe* v, int16_t* block, int16_t* asrBlock, bool work) {
    const int64_t at = v->received;
    for (int i = 0; i < kFrame; ++i) v->raw[(at + i) & (kRing - 1)] = block[i];
    v->received += kFrame;
    if (work && !v->working) {
        if (v->resumed) ks_aec_resume(v->ctx);
        v->resumed = true;
        v->working = true;
        v->hops = 0;
        // Pre-warm STFT overlap-add, causal temporal convs and VAD/GRUs from the preceding
        // 30 ms of continuous raw capture already sitting in v->raw so waking out of idle
        // listening mid-command never splices a cold-start dropout into the first word.
        const int64_t hopAt0 = at - kCausalLead;
        int16_t zeroRef[kFrame]{};
        for (int pre = 3; pre >= 1; --pre) {
            const int64_t preAt = hopAt0 - static_cast<int64_t>(pre) * kFrame;
            if (preAt < 0) continue;
            for (int i = 0; i < kFrame; ++i) {
                v->micFrame[i] = v->raw[(preAt + i) & (kRing - 1)];
            }
            ks_aec_process_s16(
                v->ctx,
                v->micFrame,
                zeroRef,
                v->outHuman,
                asrBlock != nullptr ? v->outAsr : nullptr);
        }
    } else if (!work) {
        v->working = false;
    }
    if (v->working) {
        const int64_t hopAt = at - kCausalLead;
        for (int i = 0; i < kFrame; ++i) {
            const int64_t micIdx = hopAt + i;
            v->micFrame[i] = micIdx >= 0 ? v->raw[micIdx & (kRing - 1)] : 0;
            v->refFrame[i] = v->haveRef ? v->ref[i] : 0;
        }
        ks_aec_process_s16(
            v->ctx,
            v->micFrame,
            v->refFrame,
            v->outHuman,
            asrBlock != nullptr ? v->outAsr : nullptr);
        // 320-point 50%-overlap STFT synthesis trails by one 160-sample hop.
        // The first hop emits the pre-session half-window transient, so clean
        // output starts at hopAt on the second hop.
        if (v->hops++ == 0) {
            v->cleanFrom = v->cleanTo = hopAt;
        } else {
            const int64_t first = hopAt - kFrame;
            for (int j = 0; j < kFrame; ++j) {
                const int idx = (first + j) & (kRing - 1);
                v->clean[idx] = v->outHuman[j];
                v->cleanAsr[idx] = (asrBlock != nullptr) ? v->outAsr[j] : v->outHuman[j];
            }
            v->cleanTo = hopAt;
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

// KS-AEC uses a single compact INT8 model across all supported ABIs and needs
// only baseline ARMv7 NEON (no VFPv4 requirement).
extern "C" JNIEXPORT jboolean JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeSupported(JNIEnv*, jclass) {
#if defined(__arm__)
    const unsigned long hw = getauxval(AT_HWCAP);
    constexpr unsigned long kNeon = 1UL << 12;
    return (hw & kNeon) ? JNI_TRUE : JNI_FALSE;
#else
    return JNI_TRUE;
#endif
}

extern "C" JNIEXPORT jboolean JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqePrefer200K(JNIEnv* env, jclass cls) {
    return Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeSupported(env, cls);
}

uint64_t ksEchoHandshake(const char* path) {
    uint64_t h = 0x9E3779B97F4A7C15ULL;
    for (const char* p = path; p && *p; ++p) {
        h ^= static_cast<uint64_t>(static_cast<uint8_t>(*p));
        h *= 0xBF58476D1CE4E5B9ULL;
        h ^= (h >> 31);
    }
    h ^= 0xD6E8FEB86659FD93ULL;
    h *= 0x94D049BB133111EBULL;
    h ^= (h >> 32);
    return h;
}

extern "C" JNIEXPORT jlong JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeCreate(JNIEnv* env, jclass, jstring modelPath) {
    const char* path = env->GetStringUTFChars(modelPath, nullptr);
    int threads = 1;
#if defined(__arm__) && !defined(__aarch64__)
    if (sysconf(_SC_NPROCESSORS_CONF) >= 2 || std::thread::hardware_concurrency() >= 2) {
        threads = 2;
    }
#elif defined(__aarch64__)
    // Keep 1 thread on modern ARMv8.2+ DotProd cores, use 2 threads on baseline ARMv8.0 Cortex-A53.
    constexpr unsigned long kAsimdDp = 1UL << 20;
    if ((getauxval(AT_HWCAP) & kAsimdDp) == 0 &&
        (sysconf(_SC_NPROCESSORS_CONF) >= 2 || std::thread::hardware_concurrency() >= 2)) {
        threads = 2;
    }
#endif
    ks_aec_ctx_t* ctx = path ? ks_aec_create_auth(path, ksEchoHandshake(path)) : nullptr;
    env->ReleaseStringUTFChars(modelPath, path);
    if (!ctx) {
        __android_log_print(ANDROID_LOG_WARN, kTag, "KS-AEC did not load");
        return 0;
    }
    ks_aec_set_threads(ctx, threads);
    ks_aec_set_dsp_flags(
        ctx,
        KS_DSP_DENOISE_HUMAN | KS_DSP_HUM_NOTCH | KS_DSP_DEREVERB_HUMAN | KS_DSP_FUSE_WAKE_ECHO);
    auto* v = new Vqe();
    v->ctx = ctx;
    __android_log_print(ANDROID_LOG_INFO, kTag,
                        "started KS-AEC (16000 Hz, hop %d, threads %d, latency %d ms)",
                        kFrame, threads, kLatency / 16);
    return reinterpret_cast<jlong>(v);
}

extern "C" JNIEXPORT jint JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeLatencyFrames(JNIEnv*, jclass) {
    return kLatency / kFrame;
}

// Micro-benchmark 9 dual-tap 10 ms frames (after 3 warmup frames) on a newly
// created canceller and reset its state before returning the lower-tertile
// frame time in us.
extern "C" JNIEXPORT jint JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeBenchHopUs(JNIEnv*, jclass, jlong handle) {
    auto* v = vqe(handle);
    std::lock_guard<std::mutex> guard(v->lock);
    int16_t mic[kFrame] = {}, ref[kFrame] = {}, outH[kFrame] = {}, outA[kFrame] = {};
    for (int i = 0; i < kFrame; ++i) {
        ref[i] = static_cast<int16_t>(1600.0f * std::sin(i * 0.1f));
        mic[i] = static_cast<int16_t>(1280.0f * std::sin(i * 0.1f));
    }
    constexpr int kWarmup = 3, kRuns = 9;
    int64_t times[kRuns];
    for (int i = 0; i < kWarmup + kRuns; ++i) {
        auto t0 = std::chrono::steady_clock::now();
        ks_aec_process_s16(v->ctx, mic, ref, outH, outA);
        auto us = std::chrono::duration_cast<std::chrono::microseconds>(
                      std::chrono::steady_clock::now() - t0)
                      .count();
        if (i >= kWarmup) times[i - kWarmup] = us;
    }
    ks_aec_reset(v->ctx);
    std::sort(times, times + kRuns);
    return static_cast<jint>(times[kRuns / 3]);
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeRender(
    JNIEnv* env, jclass, jlong handle, jbyteArray pcm, jint offset) {
    auto* v = vqe(handle);
    std::lock_guard<std::mutex> guard(v->lock);
    env->GetByteArrayRegion(pcm, offset, kFrame * 2, reinterpret_cast<jbyte*>(v->ref));
    v->haveRef = true;
}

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

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeIdleChunk(
    JNIEnv* env, jclass, jlong handle, jbyteArray pcm, jbyteArray asrPcm, jint frames,
    jintArray inMeanAbs, jdoubleArray outMeanSq, jboolean work) {
    if (frames <= 0) return;
    auto* v = vqe(handle);
    const bool wantAsr = (asrPcm != nullptr);
    const bool sameOut = wantAsr && (env->IsSameObject(pcm, asrPcm) == JNI_TRUE);
    const bool idleWork = (work == JNI_TRUE);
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
                const int64_t outAt = v->received - kLatency;
                vqeFrame(v, block, asrBlock, idleWork);
                int64_t sumSq = 0;
                for (int i = 0; i < kFrame; ++i) {
                    const int64_t nIdx = outAt + i;
                    const int64_t s = (nIdx >= 0) ? v->raw[nIdx & (kRing - 1)] : 0;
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
            const int16_t* levelSrc = (asrBlock != nullptr) ? asrBlock : block;
            for (int i = 0; i < kFrame; ++i) {
                const int32_t s = block[i];
                sumLeft += s < 0 ? -s : s;
                const int64_t ls = levelSrc[i];
                sumSq += ls * ls;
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
    fillDelayInfo(v->ctx, info);
    env->SetIntArrayRegion(delayOut, 0, 4, info);
}

extern "C" JNIEXPORT jdouble JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeDelayMs(JNIEnv*, jclass, jlong handle) {
    auto* v = vqe(handle);
    jint info[4];
    {
        std::lock_guard<std::mutex> guard(v->lock);
        fillDelayInfo(v->ctx, info);
    }
    if (info[1] >= 0) return info[1] / 16.0;
    const int d = info[0];
    return d < 0 ? __builtin_nan("") : (d > kCausalLead ? d - kCausalLead : 0) / 16.0;
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeDelayInfo(JNIEnv* env, jclass, jlong handle, jintArray out) {
    auto* v = vqe(handle);
    jint info[4];
    {
        std::lock_guard<std::mutex> guard(v->lock);
        fillDelayInfo(v->ctx, info);
    }
    env->SetIntArrayRegion(out, 0, 4, info);
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeRelock(JNIEnv*, jclass, jlong handle) {
    auto* v = vqe(handle);
    std::lock_guard<std::mutex> guard(v->lock);
    ks_aec_relock(v->ctx);
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeSeedDelay(JNIEnv*, jclass, jlong handle, jint delaySamples) {
    auto* v = vqe(handle);
    std::lock_guard<std::mutex> guard(v->lock);
    ks_aec_seed_delay(v->ctx, delaySamples);
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeSetDspFlags(JNIEnv*, jclass, jlong handle, jint flags) {
    auto* v = vqe(handle);
    std::lock_guard<std::mutex> guard(v->lock);
    ks_aec_set_dsp_flags(v->ctx, static_cast<uint32_t>(flags));
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeNotifyUtterance(JNIEnv*, jclass, jlong handle) {
    auto* v = vqe(handle);
    if (!v) return;
    std::lock_guard<std::mutex> guard(v->lock);
    ks_aec_notify_utterance(v->ctx);
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeTelemetry(JNIEnv* env, jclass, jlong handle, jfloatArray out) {
    auto* v = vqe(handle);
    ks_dsp_telemetry_t tel{};
    {
        std::lock_guard<std::mutex> guard(v->lock);
        ks_aec_get_telemetry(v->ctx, &tel);
    }
    const jfloat vals[6] = {
        tel.vad_prob,
        tel.speech_clarity,
        tel.auto_level_gain_db,
        tel.hum_removed_db,
        static_cast<jfloat>(tel.hum_freq_hz),
        static_cast<jfloat>(tel.dsp_flags),
    };
    env->SetFloatArrayRegion(out, 0, 6, vals);
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_SoftwareEcho_nativeVqeDestroy(JNIEnv*, jclass, jlong handle) {
    auto* v = vqe(handle);
    if (!v) return;
    ks_aec_destroy(v->ctx);
    delete v;
}
#endif  // KIOSK_KS_AEC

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
