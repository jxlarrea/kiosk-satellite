#include <jni.h>
#include <android/asset_manager.h>
#include <android/asset_manager_jni.h>
#include <android/log.h>
#include <dlfcn.h>

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <new>
#include <vector>

#ifdef __ARM_NEON
#include <arm_neon.h>
#endif

#include "third_party/onnxruntime_c_api.h"

namespace {

constexpr const char* kLogTag = "AirSwipeNative";
constexpr int kMaxInputSize = 256;
constexpr int kDefaultInputSize = 224;
constexpr int kNumClasses = 27;
constexpr int kOutFloats = kNumClasses + 7;
constexpr int kNumShifts = 10;
constexpr int kGridW = 16;
constexpr int kGridH = 12;
constexpr int kGridCells = kGridW * kGridH;

struct ShiftBaseSpec {
    int64_t c;
    int64_t stride;
};

constexpr std::array<ShiftBaseSpec, kNumShifts> kShiftBaseSpecs = {{
    {3, 4},
    {4, 8},
    {4, 8},
    {8, 16},
    {8, 16},
    {8, 16},
    {12, 16},
    {12, 16},
    {20, 32},
    {20, 32},
}};

constexpr float kFallbackInputScale = 0.01486438f;
constexpr int kFallbackInputZeroPoint = 125;
constexpr std::array<uint8_t, kNumShifts> kFallbackShiftZeroPoints = {
    125, 109, 112, 114, 144, 130, 138, 140, 120, 131,
};

constexpr const char* kInputNames[1 + kNumShifts] = {
    "input",
    "s_in_0", "s_in_1", "s_in_2", "s_in_3", "s_in_4",
    "s_in_5", "s_in_6", "s_in_7", "s_in_8", "s_in_9",
};

constexpr const char* kOutputNames[1 + kNumShifts] = {
    "logits",
    "s_out_0", "s_out_1", "s_out_2", "s_out_3", "s_out_4",
    "s_out_5", "s_out_6", "s_out_7", "s_out_8", "s_out_9",
};

std::mutex g_ort_mutex;
const OrtApi* g_ort = nullptr;
OrtEnv* g_env = nullptr;

bool checkOrt(const OrtApi* ort, OrtStatus* status, const char* what) {
    if (!status) return true;
    const char* msg = ort->GetErrorMessage(status);
    __android_log_print(ANDROID_LOG_ERROR, kLogTag, "%s failed: %s", what, msg ? msg : "unknown");
    ort->ReleaseStatus(status);
    return false;
}

void ignoreOrt(const OrtApi* ort, OrtStatus* status) {
    if (status) ort->ReleaseStatus(status);
}

const OrtApi* ensureOrtEnv() {
    std::lock_guard<std::mutex> lock(g_ort_mutex);
    if (g_ort && g_env) return g_ort;

    void* handle = dlopen("libonnxruntime.so", RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        __android_log_print(ANDROID_LOG_ERROR, kLogTag, "dlopen libonnxruntime.so failed: %s", dlerror());
        return nullptr;
    }
    using GetApiBaseFn = const OrtApiBase* (ORT_API_CALL*)(void);
    auto get_base = reinterpret_cast<GetApiBaseFn>(dlsym(handle, "OrtGetApiBase"));
    if (!get_base) {
        __android_log_print(ANDROID_LOG_ERROR, kLogTag, "OrtGetApiBase symbol missing");
        return nullptr;
    }
    const OrtApiBase* base = get_base();
    if (!base) return nullptr;

    const OrtApi* api = base->GetApi(ORT_API_VERSION);
    if (!api) api = base->GetApi(15);
    if (!api) api = base->GetApi(14);
    if (!api) api = base->GetApi(13);
    if (!api) {
        __android_log_print(ANDROID_LOG_ERROR, kLogTag, "ORT API incompatible with version %s",
                            base->GetVersionString ? base->GetVersionString() : "?");
        return nullptr;
    }
    if (!g_env) {
        if (!checkOrt(api, api->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "ks_air_swipe", &g_env), "CreateEnv")) {
            return nullptr;
        }
    }
    g_ort = api;
    return g_ort;
}

inline int clampByte(int x) {
    return x < 0 ? 0 : (x > 255 ? 255 : x);
}

struct AirSwipeEngine {
    const OrtApi* ort = nullptr;
    AAsset* asset = nullptr;
    OrtSessionOptions* session_opts = nullptr;
    OrtSession* session = nullptr;
    OrtMemoryInfo* mem_info = nullptr;

    int input_size = kDefaultInputSize;
    int input_plane = kDefaultInputSize * kDefaultInputSize;
    uint8_t input_zp = static_cast<uint8_t>(kFallbackInputZeroPoint);
    std::array<uint8_t, kNumShifts> shift_zps = kFallbackShiftZeroPoints;
    std::array<size_t, kNumShifts> shift_offsets{};
    std::array<size_t, kNumShifts> shift_counts{};
    size_t shift_arena_bytes = 0;

    uint8_t lut_r[256]{};
    uint8_t lut_g[256]{};
    uint8_t lut_b[256]{};

    std::vector<uint8_t> input_buf;
    std::vector<uint8_t> prewake_buf;
    std::array<std::vector<uint8_t>, 2> shift_arena;
    std::array<float, kNumClasses> logits_buf{};
    std::array<float, kGridCells> prev_grid{};
    std::array<float, kGridCells> curr_grid{};
    std::array<float, kGridCells> last_primed_grid{};
    bool has_prewake = false;
    bool has_prev_grid = false;
    int idle_prime_needed = 3;

    OrtValue* input_tensor = nullptr;
    OrtValue* logits_tensor = nullptr;
    std::array<std::array<OrtValue*, kNumShifts>, 2> shift_tensors{};
    int parity = 0;

    ~AirSwipeEngine() {
        if (ort) {
            for (int p = 0; p < 2; ++p) {
                for (int i = 0; i < kNumShifts; ++i) {
                    if (shift_tensors[p][i]) {
                        ort->ReleaseValue(shift_tensors[p][i]);
                        shift_tensors[p][i] = nullptr;
                    }
                }
            }
            if (logits_tensor) ort->ReleaseValue(logits_tensor);
            if (input_tensor) ort->ReleaseValue(input_tensor);
            if (mem_info) ort->ReleaseMemoryInfo(mem_info);
            if (session) ort->ReleaseSession(session);
            if (session_opts) ort->ReleaseSessionOptions(session_opts);
        }
        // Close the memory-mapped asset only after the session has released any
        // zero-copy initializer views into its pages.
        if (asset) {
            AAsset_close(asset);
            asset = nullptr;
        }
    }

    void buildQuantLuts(float in_scale, int in_zp) {
        input_zp = static_cast<uint8_t>(clampByte(in_zp));
        const float safe_scale = in_scale > 1e-6f ? in_scale : kFallbackInputScale;
        for (int v = 0; v < 256; ++v) {
            const float f = static_cast<float>(v) * (1.0f / 255.0f);
            auto quant = [&](float mean, float std_dev) -> uint8_t {
                const float norm = (f - mean) * (1.0f / std_dev);
                const int q = static_cast<int>(std::lrintf(norm / safe_scale)) + in_zp;
                return static_cast<uint8_t>(clampByte(q));
            };
            lut_r[v] = quant(0.485f, 0.229f);
            lut_g[v] = quant(0.456f, 0.224f);
            lut_b[v] = quant(0.406f, 0.225f);
        }
    }

    void loadQuantMetadata() {
        float in_scale = kFallbackInputScale;
        int in_zp = kFallbackInputZeroPoint;
        shift_zps = kFallbackShiftZeroPoints;

        OrtModelMetadata* meta = nullptr;
        OrtAllocator* alloc = nullptr;
        if (!ort->GetAllocatorWithDefaultOptions(&alloc) &&
            !ort->SessionGetModelMetadata(session, &meta) && meta && alloc) {
            char* val = nullptr;
            if (!ort->ModelMetadataLookupCustomMetadataMap(meta, alloc, "input_scale", &val) && val) {
                const float parsed = std::strtof(val, nullptr);
                if (parsed > 1e-6f) in_scale = parsed;
                ignoreOrt(ort, ort->AllocatorFree(alloc, val));
                val = nullptr;
            }
            if (!ort->ModelMetadataLookupCustomMetadataMap(meta, alloc, "input_zero_point", &val) && val) {
                in_zp = clampByte(std::atoi(val));
                ignoreOrt(ort, ort->AllocatorFree(alloc, val));
                val = nullptr;
            }
            if (!ort->ModelMetadataLookupCustomMetadataMap(meta, alloc, "shift_zero_points", &val) && val) {
                const char* cur = val;
                for (int i = 0; i < kNumShifts && *cur; ++i) {
                    char* end = nullptr;
                    const long z = std::strtol(cur, &end, 10);
                    if (end == cur) break;
                    shift_zps[i] = static_cast<uint8_t>(clampByte(static_cast<int>(z)));
                    cur = (*end == ',') ? (end + 1) : end;
                }
                ignoreOrt(ort, ort->AllocatorFree(alloc, val));
            }
        }
        if (meta) ort->ReleaseModelMetadata(meta);
        buildQuantLuts(in_scale, in_zp);
    }

    void fillRestingShiftArenas() {
        for (int p = 0; p < 2; ++p) {
            for (int i = 0; i < kNumShifts; ++i) {
                std::memset(
                    shift_arena[p].data() + shift_offsets[i],
                    shift_zps[i],
                    shift_counts[i]
                );
            }
        }
    }

    bool init(AAssetManager* mgr, const char* asset_name, int num_threads, int requested_size) {
        ort = ensureOrtEnv();
        if (!ort) return false;

        if (requested_size >= 128 && requested_size <= kMaxInputSize && (requested_size % 32) == 0) {
            input_size = requested_size;
        } else {
            input_size = kDefaultInputSize;
        }
        input_plane = input_size * input_size;

        asset = AAssetManager_open(mgr, asset_name, AASSET_MODE_BUFFER);
        if (!asset) {
            __android_log_print(ANDROID_LOG_ERROR, kLogTag, "cannot open asset %s", asset_name);
            return false;
        }
        const void* model_data = AAsset_getBuffer(asset);
        const off_t model_len = AAsset_getLength(asset);
        if (!model_data || model_len <= 0) {
            __android_log_print(ANDROID_LOG_ERROR, kLogTag, "empty model buffer for %s", asset_name);
            return false;
        }

        if (!checkOrt(ort, ort->CreateSessionOptions(&session_opts), "CreateSessionOptions")) {
            return false;
        }
        const int threads = std::clamp(num_threads, 1, 4);
        ignoreOrt(ort, ort->SetInterOpNumThreads(session_opts, 1));
        ignoreOrt(ort, ort->SetSessionGraphOptimizationLevel(session_opts, ORT_ENABLE_ALL));
        ignoreOrt(ort, ort->AddSessionConfigEntry(session_opts, "session.use_ort_model_bytes_for_initializers", "1"));
        ignoreOrt(ort, ort->AddSessionConfigEntry(session_opts, "session.intra_op.allow_spinning", "0"));
        ignoreOrt(ort, ort->AddSessionConfigEntry(session_opts, "session.set_denormal_as_zero", "1"));

        ignoreOrt(ort, ort->AddFreeDimensionOverrideByName(session_opts, "in_hw", input_size));
        ignoreOrt(ort, ort->AddFreeDimensionOverrideByName(session_opts, "s4", input_size / 4));
        ignoreOrt(ort, ort->AddFreeDimensionOverrideByName(session_opts, "s8", input_size / 8));
        ignoreOrt(ort, ort->AddFreeDimensionOverrideByName(session_opts, "s16", input_size / 16));
        ignoreOrt(ort, ort->AddFreeDimensionOverrideByName(session_opts, "s32", input_size / 32));

        bool using_xnnpack = false;
        if (ort->SessionOptionsAppendExecutionProvider) {
            char thread_buf[8];
            std::snprintf(thread_buf, sizeof(thread_buf), "%d", threads);
            const char* keys[1] = {"intra_op_num_threads"};
            const char* vals[1] = {thread_buf};
            OrtStatus* xnn_st = ort->SessionOptionsAppendExecutionProvider(
                session_opts, "XNNPACK", keys, vals, 1
            );
            if (!xnn_st) {
                using_xnnpack = true;
            } else {
                ort->ReleaseStatus(xnn_st);
            }
        }
        // Keep ORT's own intra-op pool at 1 thread when XNNPACK owns conv
        // threading so the two pools never contend.
        ignoreOrt(ort, ort->SetIntraOpNumThreads(session_opts, using_xnnpack ? 1 : threads));

        if (!checkOrt(ort, ort->CreateSessionFromArray(
                g_env, model_data, static_cast<size_t>(model_len), session_opts, &session),
                "CreateSessionFromArray")) {
            return false;
        }
        loadQuantMetadata();

        if (!checkOrt(ort, ort->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &mem_info),
                "CreateCpuMemoryInfo")) {
            return false;
        }

        input_buf.assign(3 * static_cast<size_t>(input_plane), input_zp);
        prewake_buf.assign(3 * static_cast<size_t>(input_plane), input_zp);
        const int64_t in_shape[4] = {1, input_size, input_size, 3};
        if (!checkOrt(ort, ort->CreateTensorWithDataAsOrtValue(
                mem_info, input_buf.data(), input_buf.size(),
                in_shape, 4, ONNX_TENSOR_ELEMENT_DATA_TYPE_UINT8, &input_tensor),
                "CreateTensor(input)")) {
            return false;
        }

        const int64_t out_shape[2] = {1, kNumClasses};
        if (!checkOrt(ort, ort->CreateTensorWithDataAsOrtValue(
                mem_info, logits_buf.data(), logits_buf.size() * sizeof(float),
                out_shape, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &logits_tensor),
                "CreateTensor(logits)")) {
            return false;
        }

        shift_arena_bytes = 0;
        for (int i = 0; i < kNumShifts; ++i) {
            const int64_t hw = input_size / kShiftBaseSpecs[i].stride;
            const size_t cnt = static_cast<size_t>(kShiftBaseSpecs[i].c * hw * hw);
            shift_offsets[i] = shift_arena_bytes;
            shift_counts[i] = cnt;
            shift_arena_bytes += cnt;
        }
        for (int p = 0; p < 2; ++p) {
            shift_arena[p].assign(shift_arena_bytes, 0);
        }
        fillRestingShiftArenas();

        for (int p = 0; p < 2; ++p) {
            for (int i = 0; i < kNumShifts; ++i) {
                const int64_t hw = input_size / kShiftBaseSpecs[i].stride;
                const int64_t shape[4] = {1, kShiftBaseSpecs[i].c, hw, hw};
                if (!checkOrt(ort, ort->CreateTensorWithDataAsOrtValue(
                        mem_info, shift_arena[p].data() + shift_offsets[i], shift_counts[i],
                        shape, 4, ONNX_TENSOR_ELEMENT_DATA_TYPE_UINT8, &shift_tensors[p][i]),
                        "CreateTensor(shift)")) {
                    return false;
                }
            }
        }
        parity = 0;

        // Warm ORT's arena allocator, XNNPACK prepack buffers and instruction
        // caches at load time so the first gesture never pays a cold spike.
        const auto t_cold0 = std::chrono::steady_clock::now();
        if (!step()) return false;
        const auto t_cold1 = std::chrono::steady_clock::now();
        constexpr int kWarmSteps = 4;
        for (int w = 0; w < kWarmSteps; ++w) {
            if (!step()) return false;
        }
        const auto t_hot1 = std::chrono::steady_clock::now();
        reset();

        const double cold_ms =
            std::chrono::duration<double, std::milli>(t_cold1 - t_cold0).count();
        const double hot_ms =
            std::chrono::duration<double, std::milli>(t_hot1 - t_cold1).count() / kWarmSteps;
        __android_log_print(
            ANDROID_LOG_INFO,
            kLogTag,
            "loaded %s (%lld bytes, %dx%d, xnnpack=%d, threads=%d, cold=%.2fms, hot=%.2fms)",
            asset_name,
            static_cast<long long>(model_len),
            input_size,
            input_size,
            using_xnnpack ? 1 : 0,
            threads,
            cold_ms,
            hot_ms
        );
        return true;
    }

    void reset() {
        fillRestingShiftArenas();
        parity = 0;
        has_prewake = false;
        has_prev_grid = false;
        idle_prime_needed = 3;
    }

    void fillBufferAndGridFromYuv(
        uint8_t* __restrict dst_nhwc,
        float* __restrict dst_grid,
        const uint8_t* __restrict y_ptr, size_t y_cap,
        const uint8_t* __restrict u_ptr, size_t u_cap,
        const uint8_t* __restrict v_ptr, size_t v_cap,
        int img_w, int img_h,
        int y_row_stride, int y_pix_stride,
        int u_row_stride, int u_pix_stride,
        int v_row_stride, int v_pix_stride,
        int rotation,
        bool mirror_x,
        float crop_u, float crop_v, float crop_side
    ) {
        const int sz = input_size;
        if (img_w <= 0 || img_h <= 0 ||
            y_row_stride <= 0 || y_pix_stride <= 0 ||
            u_row_stride <= 0 || u_pix_stride <= 0 ||
            v_row_stride <= 0 || v_pix_stride <= 0) {
            std::memset(dst_nhwc, input_zp, static_cast<size_t>(sz * sz * 3));
            std::fill(dst_grid, dst_grid + kGridCells, 0.0f);
            return;
        }

        const bool turned = (rotation == 90 || rotation == 270);
        const int rw = turned ? img_h : img_w;
        const int rh = turned ? img_w : img_h;
        const int max_ch = std::min(rh, std::max(1, (rw * 3 + 2) / 4));
        const int max_cw = std::min(rw, std::max(1, (max_ch * 4 + 1) / 3));
        const bool scaled = (crop_side > 0.05f && crop_side < 0.999f);
        const int cw = scaled
            ? std::clamp(
                static_cast<int>(crop_side * static_cast<float>(max_cw) + 0.5f),
                std::min(max_cw, 84),
                max_cw
            )
            : max_cw;
        const int ch = scaled
            ? std::clamp(
                static_cast<int>(crop_side * static_cast<float>(max_ch) + 0.5f),
                std::min(max_ch, 64),
                max_ch
            )
            : max_ch;
        const int ux0 = std::clamp(
            static_cast<int>(crop_u * static_cast<float>(rw) - cw * 0.5f + 0.5f),
            0,
            rw - cw
        );
        const int uy0 = std::clamp(
            static_cast<int>(crop_v * static_cast<float>(rh) - ch * 0.5f + 0.5f),
            0,
            rh - ch
        );
        const float scale_x = static_cast<float>(cw) * (1.0f / static_cast<float>(sz));
        const float scale_y = static_cast<float>(ch) * (1.0f / static_cast<float>(sz));

        int ux_tab[kMaxInputSize];
        int uy_tab[kMaxInputSize];
        int gx_tab[kMaxInputSize];
        int gy_tab[kMaxInputSize];
        for (int i = 0; i < sz; ++i) {
            const int step_x = static_cast<int>((static_cast<float>(i) + 0.5f) * scale_x);
            const int clamped_x = step_x < 0 ? 0 : (step_x >= cw ? cw - 1 : step_x);
            const int step_y = static_cast<int>((static_cast<float>(i) + 0.5f) * scale_y);
            const int clamped_y = step_y < 0 ? 0 : (step_y >= ch ? ch - 1 : step_y);
            ux_tab[i] = mirror_x ? (ux0 + cw - 1 - clamped_x) : (ux0 + clamped_x);
            uy_tab[i] = uy0 + clamped_y;
            gx_tab[i] = (i * kGridW) / sz;
            gy_tab[i] = (i * kGridH) / sz;
        }

        // Unify all 4 sensor rotations into per-row base offsets + per-column
        // byte offsets so every orientation shares the NEON inner loop.
        size_t y_ybase[kMaxInputSize], u_ybase[kMaxInputSize], v_ybase[kMaxInputSize];
        size_t y_xoff[kMaxInputSize], u_xoff[kMaxInputSize], v_xoff[kMaxInputSize];
        size_t max_yb = 0, max_ub = 0, max_vb = 0;
        size_t max_yx = 0, max_ux = 0, max_vx = 0;

        if (!turned) {
            const bool flip = (rotation == 180);
            for (int i = 0; i < sz; ++i) {
                const int px = std::clamp(flip ? (img_w - 1 - ux_tab[i]) : ux_tab[i], 0, img_w - 1);
                const int py = std::clamp(flip ? (img_h - 1 - uy_tab[i]) : uy_tab[i], 0, img_h - 1);
                y_ybase[i] = static_cast<size_t>(py) * static_cast<size_t>(y_row_stride);
                u_ybase[i] = static_cast<size_t>(py >> 1) * static_cast<size_t>(u_row_stride);
                v_ybase[i] = static_cast<size_t>(py >> 1) * static_cast<size_t>(v_row_stride);
                y_xoff[i] = static_cast<size_t>(px) * static_cast<size_t>(y_pix_stride);
                u_xoff[i] = static_cast<size_t>(px >> 1) * static_cast<size_t>(u_pix_stride);
                v_xoff[i] = static_cast<size_t>(px >> 1) * static_cast<size_t>(v_pix_stride);
                max_yb = std::max(max_yb, y_ybase[i]);
                max_ub = std::max(max_ub, u_ybase[i]);
                max_vb = std::max(max_vb, v_ybase[i]);
                max_yx = std::max(max_yx, y_xoff[i]);
                max_ux = std::max(max_ux, u_xoff[i]);
                max_vx = std::max(max_vx, v_xoff[i]);
            }
        } else {
            const bool rot90 = (rotation == 90);
            for (int i = 0; i < sz; ++i) {
                const int px_iy = std::clamp(rot90 ? uy_tab[i] : (img_w - 1 - uy_tab[i]), 0, img_w - 1);
                const int py_ix = std::clamp(rot90 ? (img_h - 1 - ux_tab[i]) : ux_tab[i], 0, img_h - 1);
                y_ybase[i] = static_cast<size_t>(px_iy) * static_cast<size_t>(y_pix_stride);
                u_ybase[i] = static_cast<size_t>(px_iy >> 1) * static_cast<size_t>(u_pix_stride);
                v_ybase[i] = static_cast<size_t>(px_iy >> 1) * static_cast<size_t>(v_pix_stride);
                y_xoff[i] = static_cast<size_t>(py_ix) * static_cast<size_t>(y_row_stride);
                u_xoff[i] = static_cast<size_t>(py_ix >> 1) * static_cast<size_t>(u_row_stride);
                v_xoff[i] = static_cast<size_t>(py_ix >> 1) * static_cast<size_t>(v_row_stride);
                max_yb = std::max(max_yb, y_ybase[i]);
                max_ub = std::max(max_ub, u_ybase[i]);
                max_vb = std::max(max_vb, v_ybase[i]);
                max_yx = std::max(max_yx, y_xoff[i]);
                max_ux = std::max(max_ux, u_xoff[i]);
                max_vx = std::max(max_vx, v_xoff[i]);
            }
        }

        if (max_yb + max_yx >= y_cap || max_ub + max_ux >= u_cap || max_vb + max_vx >= v_cap) {
            std::memset(dst_nhwc, input_zp, static_cast<size_t>(sz * sz * 3));
            std::fill(dst_grid, dst_grid + kGridCells, 0.0f);
            return;
        }

        int grid_sum[kGridCells] = {0};
        int grid_cnt[kGridCells] = {0};
        for (int iy = 0; iy < sz; ++iy) {
            const int gy_row = gy_tab[iy] * kGridW;
            for (int ix = 0; ix < sz; ++ix) {
                grid_cnt[gy_row + gx_tab[ix]] += 1;
            }
        }

        const uint8_t* __restrict lr = lut_r;
        const uint8_t* __restrict lg = lut_g;
        const uint8_t* __restrict lb_lut = lut_b;

#ifdef __ARM_NEON
        const int16x8_t v16 = vdupq_n_s16(16);
        const int16x8_t v128 = vdupq_n_s16(128);
        const uint8x8_t w_r = vdup_n_u8(77);
        const uint8x8_t w_g = vdup_n_u8(150);
        const uint8x8_t w_b = vdup_n_u8(29);
#endif

        for (int iy = 0; iy < sz; ++iy) {
            const uint8_t* __restrict y_base = y_ptr + y_ybase[iy];
            const uint8_t* __restrict u_base = u_ptr + u_ybase[iy];
            const uint8_t* __restrict v_base = v_ptr + v_ybase[iy];
            uint8_t* __restrict out = dst_nhwc + iy * sz * 3;
            const int gy_row = gy_tab[iy] * kGridW;

            int ix = 0;
#ifdef __ARM_NEON
            for (; ix + 8 <= sz; ix += 8) {
                uint8_t yb[8], ub[8], vb[8];
                for (int k = 0; k < 8; ++k) {
                    yb[k] = y_base[y_xoff[ix + k]];
                    ub[k] = u_base[u_xoff[ix + k]];
                    vb[k] = v_base[v_xoff[ix + k]];
                }
                const int16x8_t yv = vsubq_s16(vreinterpretq_s16_u16(vmovl_u8(vld1_u8(yb))), v16);
                const int16x8_t uv = vsubq_s16(vreinterpretq_s16_u16(vmovl_u8(vld1_u8(ub))), v128);
                const int16x8_t vv = vsubq_s16(vreinterpretq_s16_u16(vmovl_u8(vld1_u8(vb))), v128);

                const int16x4_t y_lo = vget_low_s16(yv), y_hi = vget_high_s16(yv);
                const int16x4_t u_lo = vget_low_s16(uv), u_hi = vget_high_s16(uv);
                const int16x4_t v_lo = vget_low_s16(vv), v_hi = vget_high_s16(vv);

                const int32x4_t yl_lo = vmlal_n_s16(vdupq_n_s32(128), y_lo, 298);
                const int32x4_t yl_hi = vmlal_n_s16(vdupq_n_s32(128), y_hi, 298);

                const uint8x8_t r8 = vqmovun_s16(vcombine_s16(
                    vshrn_n_s32(vmlal_n_s16(yl_lo, v_lo, 409), 8),
                    vshrn_n_s32(vmlal_n_s16(yl_hi, v_hi, 409), 8)));
                const uint8x8_t g8 = vqmovun_s16(vcombine_s16(
                    vshrn_n_s32(vmlsl_n_s16(vmlsl_n_s16(yl_lo, v_lo, 208), u_lo, 100), 8),
                    vshrn_n_s32(vmlsl_n_s16(vmlsl_n_s16(yl_hi, v_hi, 208), u_hi, 100), 8)));
                const uint8x8_t b8 = vqmovun_s16(vcombine_s16(
                    vshrn_n_s32(vmlal_n_s16(yl_lo, u_lo, 516), 8),
                    vshrn_n_s32(vmlal_n_s16(yl_hi, u_hi, 516), 8)));

                uint16x8_t lum16 = vmull_u8(r8, w_r);
                lum16 = vmlal_u8(lum16, g8, w_g);
                lum16 = vmlal_u8(lum16, b8, w_b);

                uint8_t rb[8], gb[8], bb[8], lum_b[8];
                vst1_u8(rb, r8);
                vst1_u8(gb, g8);
                vst1_u8(bb, b8);
                vst1_u8(lum_b, vshrn_n_u16(lum16, 8));

                for (int k = 0; k < 8; ++k) {
                    grid_sum[gy_row + gx_tab[ix + k]] += lum_b[k];
                    uint8_t* p = out + (ix + k) * 3;
                    p[0] = lr[rb[k]];
                    p[1] = lg[gb[k]];
                    p[2] = lb_lut[bb[k]];
                }
            }
#endif
            for (; ix < sz; ++ix) {
                const int yv = static_cast<int>(y_base[y_xoff[ix]]) - 16;
                const int uv = static_cast<int>(u_base[u_xoff[ix]]) - 128;
                const int vv = static_cast<int>(v_base[v_xoff[ix]]) - 128;
                const int yl = 298 * yv + 128;
                const int r = clampByte((yl + 409 * vv) >> 8);
                const int g = clampByte((yl - 208 * vv - 100 * uv) >> 8);
                const int b = clampByte((yl + 516 * uv) >> 8);
                grid_sum[gy_row + gx_tab[ix]] += (77 * r + 150 * g + 29 * b) >> 8;
                uint8_t* p = out + ix * 3;
                p[0] = lr[r];
                p[1] = lg[g];
                p[2] = lb_lut[b];
            }
        }

        for (int c = 0; c < kGridCells; ++c) {
            dst_grid[c] = grid_cnt[c] > 0
                ? static_cast<float>(grid_sum[c]) / static_cast<float>(grid_cnt[c])
                : 0.0f;
        }
    }

    static float shiftedGridSad(const float* prev_g, const float* curr_g, int dx, int dy) {
        const int y0 = std::max(0, -dy);
        const int y1 = kGridH - std::max(0, dy);
        const int x0 = std::max(0, -dx);
        const int x1 = kGridW - std::max(0, dx);
        float sum = 0.0f;
        for (int y = y0; y < y1; ++y) {
            const int cy = (y + dy) * kGridW;
            const int py = y * kGridW;
            for (int x = x0; x < x1; ++x) {
                sum += std::fabs(curr_g[cy + x + dx] - prev_g[py + x]);
            }
        }
        return sum / static_cast<float>((y1 - y0) * (x1 - x0));
    }

    static void computeGridMetrics(
        const float* prev_g,
        const float* curr_g,
        float& out_vx,
        float& out_vy,
        float& out_gate,
        float& out_med,
        float& out_area,
        float& out_cx,
        float& out_cy
    ) {
        float diffs[kGridCells];
        float sorted_diffs[kGridCells];
        for (int i = 0; i < kGridCells; ++i) {
            const float d = std::fabs(curr_g[i] - prev_g[i]);
            diffs[i] = d;
            sorted_diffs[i] = d;
        }
        constexpr int mid = kGridCells / 2;
        std::nth_element(sorted_diffs, sorted_diffs + mid, sorted_diffs + kGridCells);
        const float hi_mid = sorted_diffs[mid];
        float lo_mid = sorted_diffs[0];
        for (int i = 1; i < mid; ++i) {
            if (sorted_diffs[i] > lo_mid) lo_mid = sorted_diffs[i];
        }
        const float med = 0.5f * (lo_mid + hi_mid);
        const float gate = std::max(4.8f, 3.2f * med);

        float area = 0.0f;
        float wx_sum = 0.0f;
        float wy_sum = 0.0f;
        for (int gy = 0; gy < kGridH; ++gy) {
            const int row = gy * kGridW;
            const float fy = static_cast<float>(gy);
            for (int gx = 0; gx < kGridW; ++gx) {
                const float excess = diffs[row + gx] - gate;
                if (excess > 0.0f) {
                    const float w = std::min(excess * (1.0f / 5.5f), 1.0f);
                    area += w;
                    wx_sum += w * static_cast<float>(gx);
                    wy_sum += w * fy;
                }
            }
        }
        out_gate = gate;
        out_med = med;
        out_area = area;
        if (area >= 3.2f) {
            out_cx = wx_sum / area;
            out_cy = wy_sum / area;
            float clamped_curr[kGridCells];
            for (int i = 0; i < kGridCells; ++i) {
                const float delta = std::clamp(curr_g[i] - prev_g[i], -20.0f, 20.0f);
                clamped_curr[i] = prev_g[i] + delta;
            }
            const float vx1 = shiftedGridSad(prev_g, clamped_curr, -1, 0) - shiftedGridSad(prev_g, clamped_curr, 1, 0);
            const float vx2 = shiftedGridSad(prev_g, clamped_curr, -2, 0) - shiftedGridSad(prev_g, clamped_curr, 2, 0);
            const float vy1 = shiftedGridSad(prev_g, clamped_curr, 0, -1) - shiftedGridSad(prev_g, clamped_curr, 0, 1);
            const float vy2 = shiftedGridSad(prev_g, clamped_curr, 0, -2) - shiftedGridSad(prev_g, clamped_curr, 0, 2);
            out_vx = (std::fabs(vx1) >= std::fabs(vx2) * 0.75f) ? vx1 : vx2;
            out_vy = (std::fabs(vy1) >= std::fabs(vy2) * 0.75f) ? vy1 : vy2;
        } else {
            out_cx = -1.0f;
            out_cy = -1.0f;
            out_vx = 0.0f;
            out_vy = 0.0f;
        }
    }

    bool step() {
        const OrtValue* ins[1 + kNumShifts];
        OrtValue* outs[1 + kNumShifts];
        ins[0] = input_tensor;
        outs[0] = logits_tensor;
        const int next = 1 - parity;
        for (int i = 0; i < kNumShifts; ++i) {
            ins[1 + i] = shift_tensors[parity][i];
            outs[1 + i] = shift_tensors[next][i];
        }
        if (!checkOrt(ort, ort->Run(
                session, nullptr,
                kInputNames, ins, 1 + kNumShifts,
                kOutputNames, 1 + kNumShifts, outs),
                "OrtRun")) {
            return false;
        }
        parity = next;
        return true;
    }
};

}  // namespace

extern "C" JNIEXPORT jlong JNICALL
Java_me_jxl_kiosk_1satellite_AirSwipeTracker_nativeCreate(
    JNIEnv* env,
    jclass,
    jobject asset_manager,
    jstring model_name,
    jint num_threads,
    jint input_size
) {
    if (!asset_manager || !model_name) return 0;
    AAssetManager* mgr = AAssetManager_fromJava(env, asset_manager);
    if (!mgr) return 0;
    const char* name_chars = env->GetStringUTFChars(model_name, nullptr);
    if (!name_chars) return 0;
    auto* engine = new (std::nothrow) AirSwipeEngine();
    const bool ok = engine && engine->init(
        mgr,
        name_chars,
        static_cast<int>(num_threads),
        static_cast<int>(input_size)
    );
    env->ReleaseStringUTFChars(model_name, name_chars);
    if (!ok) {
        delete engine;
        return 0;
    }
    return reinterpret_cast<jlong>(engine);
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_AirSwipeTracker_nativeReset(
    JNIEnv*,
    jclass,
    jlong handle
) {
    if (handle == 0) return;
    reinterpret_cast<AirSwipeEngine*>(handle)->reset();
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_AirSwipeTracker_nativeCachePrewake(
    JNIEnv* env,
    jclass,
    jlong handle,
    jobject y_buf,
    jobject u_buf,
    jobject v_buf,
    jint img_w,
    jint img_h,
    jint y_row_stride,
    jint y_pix_stride,
    jint u_row_stride,
    jint u_pix_stride,
    jint v_row_stride,
    jint v_pix_stride,
    jint rotation,
    jboolean mirror_x,
    jfloat crop_u,
    jfloat crop_v,
    jfloat crop_side
) {
    if (handle == 0 || !y_buf || !u_buf || !v_buf || img_w <= 0 || img_h <= 0) return;
    const auto* y_ptr = static_cast<const uint8_t*>(env->GetDirectBufferAddress(y_buf));
    const auto* u_ptr = static_cast<const uint8_t*>(env->GetDirectBufferAddress(u_buf));
    const auto* v_ptr = static_cast<const uint8_t*>(env->GetDirectBufferAddress(v_buf));
    const jlong y_cap = env->GetDirectBufferCapacity(y_buf);
    const jlong u_cap = env->GetDirectBufferCapacity(u_buf);
    const jlong v_cap = env->GetDirectBufferCapacity(v_buf);
    if (!y_ptr || !u_ptr || !v_ptr || y_cap <= 0 || u_cap <= 0 || v_cap <= 0) return;

    auto* engine = reinterpret_cast<AirSwipeEngine*>(handle);
    engine->fillBufferAndGridFromYuv(
        engine->prewake_buf.data(),
        engine->curr_grid.data(),
        y_ptr, static_cast<size_t>(y_cap),
        u_ptr, static_cast<size_t>(u_cap),
        v_ptr, static_cast<size_t>(v_cap),
        static_cast<int>(img_w), static_cast<int>(img_h),
        static_cast<int>(y_row_stride), static_cast<int>(y_pix_stride),
        static_cast<int>(u_row_stride), static_cast<int>(u_pix_stride),
        static_cast<int>(v_row_stride), static_cast<int>(v_pix_stride),
        static_cast<int>(rotation),
        mirror_x == JNI_TRUE,
        static_cast<float>(crop_u),
        static_cast<float>(crop_v),
        static_cast<float>(crop_side)
    );
    engine->prev_grid = engine->curr_grid;
    engine->has_prewake = true;
    engine->has_prev_grid = true;

    if (engine->idle_prime_needed > 0) {
        // Park TSM's causal shift buffers on the resting background one step per
        // 320 ms idle tick so low-power ARMv7 devices never stack inferences.
        std::memcpy(
            engine->input_buf.data(),
            engine->prewake_buf.data(),
            engine->prewake_buf.size()
        );
        if (engine->step()) {
            engine->last_primed_grid = engine->curr_grid;
            engine->idle_prime_needed -= 1;
            if (engine->idle_prime_needed == 0) {
                engine->has_prewake = false;
            }
        }
    } else {
        float drift = 0.0f;
        for (int c = 0; c < kGridCells; ++c) {
            drift += std::fabs(engine->curr_grid[c] - engine->last_primed_grid[c]);
        }
        if (drift > 2.5f * static_cast<float>(kGridCells)) {
            std::memcpy(
                engine->input_buf.data(),
                engine->prewake_buf.data(),
                engine->prewake_buf.size()
            );
            if (engine->step()) {
                engine->last_primed_grid = engine->curr_grid;
                engine->has_prewake = false;
            }
        }
    }
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_AirSwipeTracker_nativePrimePrewake(
    JNIEnv*,
    jclass,
    jlong handle
) {
    if (handle == 0) return;
    auto* engine = reinterpret_cast<AirSwipeEngine*>(handle);
    if (engine->idle_prime_needed <= 0 || !engine->has_prewake) return;
    std::memcpy(
        engine->input_buf.data(),
        engine->prewake_buf.data(),
        engine->prewake_buf.size()
    );
    if (engine->step()) {
        engine->last_primed_grid = engine->curr_grid;
    }
    engine->idle_prime_needed = 0;
    engine->has_prewake = false;
}

extern "C" JNIEXPORT jboolean JNICALL
Java_me_jxl_kiosk_1satellite_AirSwipeTracker_nativeStep(
    JNIEnv* env,
    jclass,
    jlong handle,
    jobject y_buf,
    jobject u_buf,
    jobject v_buf,
    jint img_w,
    jint img_h,
    jint y_row_stride,
    jint y_pix_stride,
    jint u_row_stride,
    jint u_pix_stride,
    jint v_row_stride,
    jint v_pix_stride,
    jint rotation,
    jboolean mirror_x,
    jfloat crop_u,
    jfloat crop_v,
    jfloat crop_side,
    jfloatArray out_logits_and_flow
) {
    if (handle == 0 || !y_buf || !u_buf || !v_buf || !out_logits_and_flow) return JNI_FALSE;
    if (img_w <= 0 || img_h <= 0 || env->GetArrayLength(out_logits_and_flow) < kOutFloats) {
        return JNI_FALSE;
    }

    const auto* y_ptr = static_cast<const uint8_t*>(env->GetDirectBufferAddress(y_buf));
    const auto* u_ptr = static_cast<const uint8_t*>(env->GetDirectBufferAddress(u_buf));
    const auto* v_ptr = static_cast<const uint8_t*>(env->GetDirectBufferAddress(v_buf));
    const jlong y_cap = env->GetDirectBufferCapacity(y_buf);
    const jlong u_cap = env->GetDirectBufferCapacity(u_buf);
    const jlong v_cap = env->GetDirectBufferCapacity(v_buf);
    if (!y_ptr || !u_ptr || !v_ptr || y_cap <= 0 || u_cap <= 0 || v_cap <= 0) return JNI_FALSE;

    auto* engine = reinterpret_cast<AirSwipeEngine*>(handle);
    engine->fillBufferAndGridFromYuv(
        engine->input_buf.data(),
        engine->curr_grid.data(),
        y_ptr, static_cast<size_t>(y_cap),
        u_ptr, static_cast<size_t>(u_cap),
        v_ptr, static_cast<size_t>(v_cap),
        static_cast<int>(img_w), static_cast<int>(img_h),
        static_cast<int>(y_row_stride), static_cast<int>(y_pix_stride),
        static_cast<int>(u_row_stride), static_cast<int>(u_pix_stride),
        static_cast<int>(v_row_stride), static_cast<int>(v_pix_stride),
        static_cast<int>(rotation),
        mirror_x == JNI_TRUE,
        static_cast<float>(crop_u),
        static_cast<float>(crop_v),
        static_cast<float>(crop_side)
    );

    float vx = 0.0f;
    float vy = 0.0f;
    float gate = 0.0f;
    float med = 0.0f;
    float area = 0.0f;
    float cx = -1.0f;
    float cy = -1.0f;
    if (engine->has_prev_grid) {
        AirSwipeEngine::computeGridMetrics(
            engine->prev_grid.data(),
            engine->curr_grid.data(),
            vx,
            vy,
            gate,
            med,
            area,
            cx,
            cy
        );
    }
    engine->prev_grid = engine->curr_grid;
    engine->has_prev_grid = true;
    engine->idle_prime_needed = 2;

    if (!engine->step()) return JNI_FALSE;

    float out_buf[kOutFloats];
    std::memcpy(out_buf, engine->logits_buf.data(), kNumClasses * sizeof(float));
    out_buf[kNumClasses] = vx;
    out_buf[kNumClasses + 1] = vy;
    out_buf[kNumClasses + 2] = gate;
    out_buf[kNumClasses + 3] = med;
    out_buf[kNumClasses + 4] = area;
    out_buf[kNumClasses + 5] = cx;
    out_buf[kNumClasses + 6] = cy;
    env->SetFloatArrayRegion(out_logits_and_flow, 0, kOutFloats, out_buf);
    return JNI_TRUE;
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_AirSwipeTracker_nativeClose(
    JNIEnv*,
    jclass,
    jlong handle
) {
    if (handle == 0) return;
    delete reinterpret_cast<AirSwipeEngine*>(handle);
}
