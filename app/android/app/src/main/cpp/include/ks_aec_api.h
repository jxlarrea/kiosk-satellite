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

#ifdef __cplusplus
}  // extern "C"
#endif
