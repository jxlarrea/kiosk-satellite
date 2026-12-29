#pragma once
// Standalone C ABI for KS-Wake (16 kHz, native 10 ms / 160-sample framing, zero external dependencies).

#include <stddef.h>
#include <stdint.h>

#if defined(_WIN32)
#define KS_WW_API __declspec(dllexport)
#elif defined(__GNUC__) || defined(__clang__)
#define KS_WW_API __attribute__((visibility("default")))
#else
#define KS_WW_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct ks_ww_ctx ks_ww_ctx_t;

enum ks_ww_keyword_flags_e {
    KS_WW_KW_NONE    = 0u,
    KS_WW_KW_IS_STOP = (1u << 0),  // Interrupt/stop word rather than wake word
    KS_WW_KW_ARMED   = (1u << 1),  // Initially armed for detection
};

enum ks_ww_playback_flags_e {
    KS_WW_PLAYBACK_IDLE  = 0u,
    KS_WW_PLAYBACK_MUSIC = (1u << 0),
    KS_WW_PLAYBACK_TTS   = (1u << 1),
    KS_WW_PLAYBACK_ALARM = (1u << 2),
    KS_WW_HW_AEC_ACTIVE  = (1u << 3),
};

enum ks_ww_event_kind_e {
    KS_WW_EVENT_NONE      = 0,
    KS_WW_EVENT_DETECTION = 1,
    KS_WW_EVENT_NEAR_MISS = 2,
};

typedef struct ks_ww_sideband {
    uint32_t playback_flags;   // Active ks_ww_playback_flags_e bitmask
    float echo_active;         // [0..1] active speaker echo indicator from KS-AEC
    float vad_prob;            // [0..1] echo-immune near-end speech probability from KS-AEC
    float speech_clarity;      // [0..1] near-end speech clarity and DRR score from KS-AEC
    float band_echo_ratio[4];  // [0..1] 4-subband residual reliability (1.0 = clean)
} ks_ww_sideband_t;

typedef struct ks_ww_event {
    int32_t kind;              // ks_ww_event_kind_e
    int32_t keyword_slot;      // Slot index returned by ks_ww_add_keyword*
    int64_t start_sample;      // Sample-accurate wake word start on the stream timeline
    int64_t end_sample;        // Sample-accurate wake word end (wakeEndSample)
    float stage1_llr;          // Stage 1 WFST log-odds lattice score
    float stage2_score;        // Stage 2 calibrated verification probability [0..1]
    float accept_threshold;    // Effective state-conditioned threshold [0..1]
    float min_slot_score;      // Weakest phoneme or boundary slot verification logit
} ks_ww_event_t;

// Loads an encrypted .kswake shared Stage 1 backbone verified against host identity and caller handshake.
KS_WW_API ks_ww_ctx_t* ks_ww_create_auth(const char* backbone_path, uint64_t auth_token);

// Loads an encrypted .kswake keyword pack (WFST graph + Stage 2 verifier) into the shared context.
// Returns non-negative keyword_slot on success or -1 on failure.
KS_WW_API int ks_ww_add_keyword_auth(
    ks_ww_ctx_t* ctx,
    const char* keyword_path,
    uint64_t auth_token,
    uint32_t kw_flags);

#ifndef KSWW_PREBUILT_RELEASE
KS_WW_API ks_ww_ctx_t* ks_ww_create(const char* backbone_path);
KS_WW_API ks_ww_ctx_t* ks_ww_create_from_memory(const void* model_bytes, size_t model_size);
KS_WW_API ks_ww_ctx_t* ks_ww_create_from_memory_test_host(
    const void* model_bytes,
    size_t model_size,
    uint64_t auth_delta,
    const char* host_pkg_override);

KS_WW_API int ks_ww_add_keyword(ks_ww_ctx_t* ctx, const char* keyword_path, uint32_t kw_flags);
KS_WW_API int ks_ww_add_keyword_from_memory(
    ks_ww_ctx_t* ctx,
    const void* model_bytes,
    size_t model_size,
    uint32_t kw_flags);
KS_WW_API int ks_ww_add_keyword_from_memory_test_host(
    ks_ww_ctx_t* ctx,
    const void* model_bytes,
    size_t model_size,
    uint64_t auth_delta,
    const char* host_pkg_override,
    uint32_t kw_flags);

// Direct diagnostic and Python QAT parity verification entry points (omitted from release prebuilts).
KS_WW_API int ks_ww_extract_features_f32(
    ks_ww_ctx_t* ctx,
    const float* pcm,
    int num_samples,
    float* out_features_t_2_64);

KS_WW_API int ks_ww_forward_backbone_features_f32(
    ks_ww_ctx_t* ctx,
    const float* features_t_2_64,
    int num_frames_10ms,
    float* out_phoneme_logits_t20_60,
    float* out_art_logits_t20_16,
    float* out_emb_t20_128);

KS_WW_API int ks_ww_verify_span_raw_f32(
    ks_ww_ctx_t* ctx,
    int keyword_slot,
    const float* span_grid_32_164,
    const float* slot_centers,
    int num_slots,
    const float* context8,
    float* out_prob,
    float* out_slot_logits);

// Multi-threaded C++17 batch WFST scorer for fast Stage 2 training span harvesting.
KS_WW_API int ks_ww_wfst_score_batch_f32(
    const float* meta16,
    const int32_t* nodes_i32,
    const float* nodes_f32,
    int num_nodes,
    const int32_t* arcs_i32,
    const float* arcs_f32,
    int num_arcs,
    const float* ph_logits_b_t_60,
    const float* art_logits_b_t_16,
    int batch_size,
    int num_frames20,
    int num_threads,
    int32_t* out_valid_b,
    int32_t* out_start_end_b_2,
    float* out_llr_bm_b_2,
    float* out_slot_frames_b_16);
#endif

KS_WW_API void ks_ww_destroy(ks_ww_ctx_t* ctx);
KS_WW_API void ks_ww_reset(ks_ww_ctx_t* ctx);
KS_WW_API void ks_ww_set_threads(ks_ww_ctx_t* ctx, int num_threads);

KS_WW_API void ks_ww_set_keyword_armed(ks_ww_ctx_t* ctx, int keyword_slot, int armed);
KS_WW_API void ks_ww_set_keyword_threshold_offset(ks_ww_ctx_t* ctx, int keyword_slot, float offset);
KS_WW_API void ks_ww_set_keyword_cooldown_ms(ks_ww_ctx_t* ctx, int keyword_slot, int cooldown_ms);
KS_WW_API void ks_ww_set_near_misses_enabled(ks_ww_ctx_t* ctx, int enabled);
KS_WW_API int ks_ww_num_keywords(const ks_ww_ctx_t* ctx);
KS_WW_API int64_t ks_ww_processed_samples(const ks_ww_ctx_t* ctx);

// Processes one 10 ms (160-sample at 16 kHz) audio hop across the shared Stage 1 backbone
// and all armed keyword lattices + on-demand Stage 2 verifiers.
// sideband may be NULL when KS-AEC telemetry is inactive.
// Returns the number of events written to out_events (0 when no trigger or near-miss occurred).
KS_WW_API int ks_ww_process_s16(
    ks_ww_ctx_t* ctx,
    const int16_t* pcm160,
    const ks_ww_sideband_t* sideband,
    ks_ww_event_t* out_events,
    int max_events);

KS_WW_API int ks_ww_process_f32(
    ks_ww_ctx_t* ctx,
    const float* pcm160,
    const ks_ww_sideband_t* sideband,
    ks_ww_event_t* out_events,
    int max_events);

// Queries the latest rolling peak score and effective thresholds for a loaded keyword slot.
KS_WW_API float ks_ww_last_stage1_llr(const ks_ww_ctx_t* ctx, int keyword_slot);
KS_WW_API float ks_ww_last_stage2_score(const ks_ww_ctx_t* ctx, int keyword_slot);
KS_WW_API float ks_ww_effective_threshold(
    const ks_ww_ctx_t* ctx,
    int keyword_slot,
    const ks_ww_sideband_t* sideband);
KS_WW_API float ks_ww_effective_stage1_threshold(const ks_ww_ctx_t* ctx, int keyword_slot);

#ifdef __cplusplus
}  // extern "C"
#endif
