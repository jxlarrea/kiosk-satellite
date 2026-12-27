#pragma once
// Standalone C ABI for KS-AEC (16 kHz, native 10 ms / 160-sample framing, zero external dependencies).

#include <stddef.h>
#include <stdint.h>

#if defined(_WIN32)
#define KS_AEC_API __declspec(dllexport)
#elif defined(__GNUC__) || defined(__clang__)
#define KS_AEC_API __attribute__((visibility("default")))
#else
#define KS_AEC_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct ks_aec_ctx ks_aec_ctx_t;

// Loads an encrypted .ksaec INT8 model verified against the host application and caller handshake.
KS_AEC_API ks_aec_ctx_t* ks_aec_create_auth(const char* model_path, uint64_t auth_token);


KS_AEC_API void ks_aec_destroy(ks_aec_ctx_t* ctx);

// State lifecycle controls
KS_AEC_API void ks_aec_reset(ks_aec_ctx_t* ctx);
KS_AEC_API void ks_aec_resume(ks_aec_ctx_t* ctx);
KS_AEC_API void ks_aec_relock(ks_aec_ctx_t* ctx);
KS_AEC_API void ks_aec_seed_delay(ks_aec_ctx_t* ctx, int shift_samples);
KS_AEC_API void ks_aec_set_threads(ks_aec_ctx_t* ctx, int num_threads);
KS_AEC_API void ks_aec_notify_utterance(ks_aec_ctx_t* ctx);

// Processes one 10 ms (160-sample) frame at 16 kHz.
// Either out_human160 or out_asr160 may be NULL when only one head is required,
// or both may be provided simultaneously for zero-duplicate encoder/bottleneck/decoder cost.
KS_AEC_API void ks_aec_process_f32(
    ks_aec_ctx_t* ctx,
    const float* mic160,
    const float* ref160,
    float* out_human160,
    float* out_asr160);

KS_AEC_API void ks_aec_process_s16(
    ks_aec_ctx_t* ctx,
    const int16_t* mic160,
    const int16_t* ref160,
    int16_t* out_human160,
    int16_t* out_asr160);


// Writes [applied_shift_samples, physical_lag_samples, delay_confident_flag, gcc_window_count] into info4.
KS_AEC_API void ks_aec_delay_info(const ks_aec_ctx_t* ctx, int32_t info4[4]);

// KS-AEC mode bitmask for Tap 1 (out_human160) voice cleanup and echo post-filtering.
// Tap 2 (out_asr160) always preserves idle pass-through for wake-word safety.
enum ks_dsp_flags_e {
    KS_DSP_NONE             = 0u,
    KS_DSP_DENOISE_HUMAN    = (1u << 0),  // Run Head 1 neural denoise and de-hiss even when ref is idle
    KS_DSP_HUM_NOTCH        = (1u << 1),  // Adaptive 50/60 Hz harmonic phase-locked mains hum canceller
    KS_DSP_DEREVERB_HUMAN   = (1u << 2),  // Tap 1 late-reverb tail suppressor
    KS_DSP_AUTO_LEVEL_HUMAN = (1u << 3),  // Tap 1 neural-VAD-gated far-field speech auto-leveler
    KS_DSP_ALWAYS_VAD       = (1u << 4),  // Keep 10 ms echo-immune neural VAD active during idle
    KS_DSP_FUSE_WAKE_ECHO   = (1u << 5),  // Blend 50/50 Head 1 + Head 2 on Tap 2 strictly during active echo
    KS_DSP_ECHO_POSTFILTER  = (1u << 6),  // Tap 1 single-talk loudspeaker echo residual post-filter
    KS_DSP_DEFAULT_SUITE    = (KS_DSP_DENOISE_HUMAN | KS_DSP_HUM_NOTCH | KS_DSP_DEREVERB_HUMAN | KS_DSP_ALWAYS_VAD | KS_DSP_FUSE_WAKE_ECHO | KS_DSP_ECHO_POSTFILTER),
};

typedef struct ks_dsp_telemetry {
    float vad_prob;            // [0..1] 10 ms echo-immune near-end speech probability
    float speech_clarity;      // [0..1] coherent near-end speech clarity and DRR score
    float auto_level_gain_db;  // Current Tap 1 speech-gated auto-leveler gain in dB
    float hum_removed_db;      // Measured 50/60 Hz harmonic hum reduction in dB
    int32_t hum_freq_hz;       // Locked mains hum fundamental (0, 50 or 60)
    uint32_t dsp_flags;        // Active ks_dsp_flags_e bitmask
} ks_dsp_telemetry_t;

KS_AEC_API void ks_aec_set_dsp_flags(ks_aec_ctx_t* ctx, uint32_t flags);
KS_AEC_API uint32_t ks_aec_get_dsp_flags(const ks_aec_ctx_t* ctx);
KS_AEC_API void ks_aec_get_telemetry(const ks_aec_ctx_t* ctx, ks_dsp_telemetry_t* out_telemetry);

#ifdef __cplusplus
}  // extern "C"
#endif
