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
#include <cstring>
#include <mutex>
#include <new>
#include <vector>

#include "third_party/onnxruntime_c_api.h"

namespace {

constexpr const char* kLogTag = "AirSwipeNative";
constexpr int kInputSize = 224;
constexpr int kInputPlane = kInputSize * kInputSize;
constexpr int kNumClasses = 27;
constexpr int kOutFloats = kNumClasses + 7;
constexpr int kNumShifts = 10;
constexpr int kGridW = 16;
constexpr int kGridH = 12;
constexpr int kGridCells = kGridW * kGridH;

struct ShiftSpec {
    int64_t c;
    int64_t h;
    int64_t w;
};

constexpr std::array<ShiftSpec, kNumShifts> kShiftSpecs = {{
    {3, 56, 56},
    {4, 28, 28},
    {4, 28, 28},
    {8, 14, 14},
    {8, 14, 14},
    {8, 14, 14},
    {12, 14, 14},
    {12, 14, 14},
    {20, 7, 7},
    {20, 7, 7},
}};

constexpr size_t totalShiftFloats() {
    size_t sum = 0;
    for (const auto& s : kShiftSpecs) {
        sum += static_cast<size_t>(s.c * s.h * s.w);
    }
    return sum;
}

constexpr size_t kShiftArenaFloats = totalShiftFloats();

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

std::once_flag g_lut_once;
float g_norm_r[256];
float g_norm_g[256];
float g_norm_b[256];

void initLuts() {
    for (int v = 0; v < 256; ++v) {
        const float f = static_cast<float>(v) * (1.0f / 255.0f);
        g_norm_r[v] = (f - 0.485f) * (1.0f / 0.229f);
        g_norm_g[v] = (f - 0.456f) * (1.0f / 0.224f);
        g_norm_b[v] = (f - 0.406f) * (1.0f / 0.225f);
    }
}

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

    std::vector<float> input_buf;
    std::vector<float> prewake_buf;
    std::array<std::vector<float>, 2> shift_arena;
    std::array<float, kNumClasses> logits_buf{};
    std::array<float, kGridCells> prev_grid{};
    std::array<float, kGridCells> curr_grid{};
    std::array<float, kGridCells> last_primed_grid{};
    bool has_prewake = false;
    bool has_prev_grid = false;
    bool ever_primed_bg = false;
    bool idle_primed = false;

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

    bool init(AAssetManager* mgr, const char* asset_name, int num_threads) {
        std::call_once(g_lut_once, initLuts);
        ort = ensureOrtEnv();
        if (!ort) return false;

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
        ignoreOrt(ort, ort->SetIntraOpNumThreads(session_opts, threads));
        ignoreOrt(ort, ort->SetInterOpNumThreads(session_opts, 1));
        ignoreOrt(ort, ort->SetSessionGraphOptimizationLevel(session_opts, ORT_ENABLE_ALL));
        ignoreOrt(ort, ort->AddSessionConfigEntry(session_opts, "session.use_ort_model_bytes_for_initializers", "1"));
        ignoreOrt(ort, ort->AddSessionConfigEntry(session_opts, "session.intra_op.allow_spinning", "0"));

        if (!checkOrt(ort, ort->CreateSessionFromArray(
                g_env, model_data, static_cast<size_t>(model_len), session_opts, &session),
                "CreateSessionFromArray")) {
            return false;
        }
        if (!checkOrt(ort, ort->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &mem_info),
                "CreateCpuMemoryInfo")) {
            return false;
        }

        input_buf.assign(3 * kInputPlane, 0.0f);
        prewake_buf.assign(3 * kInputPlane, 0.0f);
        const int64_t in_shape[4] = {1, 3, kInputSize, kInputSize};
        if (!checkOrt(ort, ort->CreateTensorWithDataAsOrtValue(
                mem_info, input_buf.data(), input_buf.size() * sizeof(float),
                in_shape, 4, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &input_tensor),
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

        for (int p = 0; p < 2; ++p) {
            shift_arena[p].assign(kShiftArenaFloats, 0.0f);
            size_t offset = 0;
            for (int i = 0; i < kNumShifts; ++i) {
                const auto& sp = kShiftSpecs[i];
                const size_t count = static_cast<size_t>(sp.c * sp.h * sp.w);
                const int64_t shape[4] = {1, sp.c, sp.h, sp.w};
                if (!checkOrt(ort, ort->CreateTensorWithDataAsOrtValue(
                        mem_info, shift_arena[p].data() + offset, count * sizeof(float),
                        shape, 4, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &shift_tensors[p][i]),
                        "CreateTensor(shift)")) {
                    return false;
                }
                offset += count;
            }
        }
        parity = 0;

        // Warm ORT's arena allocator, prepack buffers and instruction caches
        // at load time so the user's first gesture never pays a cold-run spike.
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
            "loaded %s (%lld bytes, threads=%d, cold=%.2fms, hot=%.2fms)",
            asset_name,
            static_cast<long long>(model_len),
            threads,
            cold_ms,
            hot_ms
        );
        return true;
    }

    void reset() {
        std::fill(shift_arena[0].begin(), shift_arena[0].end(), 0.0f);
        std::fill(shift_arena[1].begin(), shift_arena[1].end(), 0.0f);
        parity = 0;
        has_prewake = false;
        has_prev_grid = false;
        ever_primed_bg = false;
        idle_primed = false;
    }

    void fillBufferAndGridFromYuv(
        float* __restrict dst_buf,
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
        const bool turned = (rotation == 90 || rotation == 270);
        const int rw = turned ? img_h : img_w;
        const int rh = turned ? img_w : img_h;
        const int min_dim = std::min(rw, rh);
        const int side = (crop_side > 0.05f && crop_side < 0.999f)
            ? std::clamp(static_cast<int>(crop_side * static_cast<float>(min_dim) + 0.5f), 64, min_dim)
            : min_dim;
        const int ux0 = std::clamp(static_cast<int>(crop_u * static_cast<float>(rw) - side * 0.5f + 0.5f), 0, rw - side);
        const int uy0 = std::clamp(static_cast<int>(crop_v * static_cast<float>(rh) - side * 0.5f + 0.5f), 0, rh - side);
        const float scale = static_cast<float>(side) * (1.0f / static_cast<float>(kInputSize));

        int ux_tab[kInputSize];
        int uy_tab[kInputSize];
        int gx_tab[kInputSize];
        int gy_tab[kInputSize];
        for (int i = 0; i < kInputSize; ++i) {
            const int step = static_cast<int>((static_cast<float>(i) + 0.5f) * scale);
            const int clamped = step < 0 ? 0 : (step >= side ? side - 1 : step);
            ux_tab[i] = mirror_x ? (ux0 + side - 1 - clamped) : (ux0 + clamped);
            uy_tab[i] = uy0 + clamped;
            gx_tab[i] = (i * kGridW) / kInputSize;
            gy_tab[i] = (i * kGridH) / kInputSize;
        }

        int grid_sum[kGridCells] = {0};
        int grid_cnt[kGridCells] = {0};

        float* __restrict dst_r = dst_buf;
        float* __restrict dst_g = dst_r + kInputPlane;
        float* __restrict dst_b = dst_g + kInputPlane;

        auto writePixel = [&](int out_idx, int cell_idx, int px, int py) {
            const size_t y_idx = static_cast<size_t>(py) * static_cast<size_t>(y_row_stride) +
                                 static_cast<size_t>(px) * static_cast<size_t>(y_pix_stride);
            const size_t cx = static_cast<size_t>(px >> 1);
            const size_t cy = static_cast<size_t>(py >> 1);
            const size_t u_idx = cy * static_cast<size_t>(u_row_stride) + cx * static_cast<size_t>(u_pix_stride);
            const size_t v_idx = cy * static_cast<size_t>(v_row_stride) + cx * static_cast<size_t>(v_pix_stride);
            if (y_idx < y_cap && u_idx < u_cap && v_idx < v_cap) {
                const int raw_y = static_cast<int>(y_ptr[y_idx]);
                const int yv = raw_y - 16;
                const int uv = static_cast<int>(u_ptr[u_idx]) - 128;
                const int vv = static_cast<int>(v_ptr[v_idx]) - 128;
                const int yl = 298 * yv + 128;
                const int r = clampByte((yl + 409 * vv) >> 8);
                const int g = clampByte((yl - 208 * vv - 100 * uv) >> 8);
                const int b = clampByte((yl + 516 * uv) >> 8);
                // Match sRGB Rec.601 luma dynamic range across TV/full-range YUV.
                grid_sum[cell_idx] += (77 * r + 150 * g + 29 * b) >> 8;
                grid_cnt[cell_idx] += 1;
                dst_r[out_idx] = g_norm_r[r];
                dst_g[out_idx] = g_norm_g[g];
                dst_b[out_idx] = g_norm_b[b];
            } else {
                dst_r[out_idx] = 0.0f;
                dst_g[out_idx] = 0.0f;
                dst_b[out_idx] = 0.0f;
            }
        };

        if (rotation == 0) {
            for (int iy = 0; iy < kInputSize; ++iy) {
                const int py = uy_tab[iy];
                const size_t y_row = static_cast<size_t>(py) * static_cast<size_t>(y_row_stride);
                const size_t cy = static_cast<size_t>(py >> 1);
                const size_t u_row = cy * static_cast<size_t>(u_row_stride);
                const size_t v_row = cy * static_cast<size_t>(v_row_stride);
                const int row_out = iy * kInputSize;
                const int gy_row = gy_tab[iy] * kGridW;
                for (int ix = 0; ix < kInputSize; ++ix) {
                    const int px = ux_tab[ix];
                    const size_t y_idx = y_row + static_cast<size_t>(px) * static_cast<size_t>(y_pix_stride);
                    const size_t cx = static_cast<size_t>(px >> 1);
                    const size_t u_idx = u_row + cx * static_cast<size_t>(u_pix_stride);
                    const size_t v_idx = v_row + cx * static_cast<size_t>(v_pix_stride);
                    const int out_idx = row_out + ix;
                    const int cell_idx = gy_row + gx_tab[ix];
                    if (y_idx < y_cap && u_idx < u_cap && v_idx < v_cap) {
                        const int raw_y = static_cast<int>(y_ptr[y_idx]);
                        const int yv = raw_y - 16;
                        const int uv = static_cast<int>(u_ptr[u_idx]) - 128;
                        const int vv = static_cast<int>(v_ptr[v_idx]) - 128;
                        const int yl = 298 * yv + 128;
                        const int r = clampByte((yl + 409 * vv) >> 8);
                        const int g = clampByte((yl - 208 * vv - 100 * uv) >> 8);
                        const int b = clampByte((yl + 516 * uv) >> 8);
                        grid_sum[cell_idx] += (77 * r + 150 * g + 29 * b) >> 8;
                        grid_cnt[cell_idx] += 1;
                        dst_r[out_idx] = g_norm_r[r];
                        dst_g[out_idx] = g_norm_g[g];
                        dst_b[out_idx] = g_norm_b[b];
                    } else {
                        dst_r[out_idx] = 0.0f;
                        dst_g[out_idx] = 0.0f;
                        dst_b[out_idx] = 0.0f;
                    }
                }
            }
        } else if (rotation == 180) {
            for (int iy = 0; iy < kInputSize; ++iy) {
                const int py = img_h - 1 - uy_tab[iy];
                const int row_out = iy * kInputSize;
                const int gy_row = gy_tab[iy] * kGridW;
                for (int ix = 0; ix < kInputSize; ++ix) {
                    writePixel(row_out + ix, gy_row + gx_tab[ix], img_w - 1 - ux_tab[ix], py);
                }
            }
        } else if (rotation == 90) {
            for (int iy = 0; iy < kInputSize; ++iy) {
                const int px = uy_tab[iy];
                const int row_out = iy * kInputSize;
                const int gy_row = gy_tab[iy] * kGridW;
                for (int ix = 0; ix < kInputSize; ++ix) {
                    writePixel(row_out + ix, gy_row + gx_tab[ix], px, img_h - 1 - ux_tab[ix]);
                }
            }
        } else {
            for (int iy = 0; iy < kInputSize; ++iy) {
                const int px = img_w - 1 - uy_tab[iy];
                const int row_out = iy * kInputSize;
                const int gy_row = gy_tab[iy] * kGridW;
                for (int ix = 0; ix < kInputSize; ++ix) {
                    writePixel(row_out + ix, gy_row + gx_tab[ix], px, ux_tab[ix]);
                }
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
        float& out_c3,
        float& out_c8,
        float& out_energy,
        float& out_cx,
        float& out_cy
    ) {
        int c3 = 0;
        int c8 = 0;
        float sum_diff = 0.0f;
        float w_sum = 0.0f;
        float wx_sum = 0.0f;
        float wy_sum = 0.0f;
        for (int gy = 0; gy < kGridH; ++gy) {
            const int row = gy * kGridW;
            for (int gx = 0; gx < kGridW; ++gx) {
                const float diff = std::fabs(curr_g[row + gx] - prev_g[row + gx]);
                sum_diff += diff;
                if (diff > 3.5f) {
                    ++c3;
                    w_sum += diff;
                    wx_sum += diff * static_cast<float>(gx);
                    wy_sum += diff * static_cast<float>(gy);
                }
                if (diff > 8.0f) {
                    ++c8;
                }
            }
        }
        out_c3 = static_cast<float>(c3);
        out_c8 = static_cast<float>(c8);
        out_energy = sum_diff * (1.0f / static_cast<float>(kGridCells));
        if (c3 >= 4 && w_sum > 0.0f) {
            out_cx = wx_sum / w_sum;
            out_cy = wy_sum / w_sum;
            const float vx1 = shiftedGridSad(prev_g, curr_g, -1, 0) - shiftedGridSad(prev_g, curr_g, 1, 0);
            const float vx2 = shiftedGridSad(prev_g, curr_g, -2, 0) - shiftedGridSad(prev_g, curr_g, 2, 0);
            const float vy1 = shiftedGridSad(prev_g, curr_g, 0, -1) - shiftedGridSad(prev_g, curr_g, 0, 1);
            const float vy2 = shiftedGridSad(prev_g, curr_g, 0, -2) - shiftedGridSad(prev_g, curr_g, 0, 2);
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
    jint num_threads
) {
    if (!asset_manager || !model_name) return 0;
    AAssetManager* mgr = AAssetManager_fromJava(env, asset_manager);
    if (!mgr) return 0;
    const char* name_chars = env->GetStringUTFChars(model_name, nullptr);
    if (!name_chars) return 0;
    auto* engine = new (std::nothrow) AirSwipeEngine();
    const bool ok = engine && engine->init(mgr, name_chars, static_cast<int>(num_threads));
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
    if (!engine->ever_primed_bg) {
        std::memcpy(
            engine->input_buf.data(),
            engine->prewake_buf.data(),
            engine->prewake_buf.size() * sizeof(float)
        );
        for (int i = 0; i < 3; ++i) {
            if (!engine->step()) break;
        }
        engine->last_primed_grid = engine->curr_grid;
        engine->ever_primed_bg = true;
        engine->idle_primed = true;
        engine->has_prewake = false;
    } else if (!engine->idle_primed) {
        // Park TSM's causal shift buffers on the resting background right after
        // a gesture burst ends so the next wake frame pays zero extra steps.
        std::memcpy(
            engine->input_buf.data(),
            engine->prewake_buf.data(),
            engine->prewake_buf.size() * sizeof(float)
        );
        for (int i = 0; i < 2; ++i) {
            if (!engine->step()) break;
        }
        engine->last_primed_grid = engine->curr_grid;
        engine->idle_primed = true;
        engine->has_prewake = false;
    } else {
        float drift = 0.0f;
        for (int c = 0; c < kGridCells; ++c) {
            drift += std::fabs(engine->curr_grid[c] - engine->last_primed_grid[c]);
        }
        if (drift > 2.5f * static_cast<float>(kGridCells)) {
            std::memcpy(
                engine->input_buf.data(),
                engine->prewake_buf.data(),
                engine->prewake_buf.size() * sizeof(float)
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
    if (engine->idle_primed || !engine->has_prewake) return;
    std::memcpy(
        engine->input_buf.data(),
        engine->prewake_buf.data(),
        engine->prewake_buf.size() * sizeof(float)
    );
    engine->step();
    engine->idle_primed = true;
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
    float c3 = 0.0f;
    float c8 = 0.0f;
    float energy = 0.0f;
    float cx = -1.0f;
    float cy = -1.0f;
    if (engine->has_prev_grid) {
        AirSwipeEngine::computeGridMetrics(
            engine->prev_grid.data(),
            engine->curr_grid.data(),
            vx,
            vy,
            c3,
            c8,
            energy,
            cx,
            cy
        );
    }
    engine->prev_grid = engine->curr_grid;
    engine->has_prev_grid = true;
    engine->idle_primed = false;

    if (!engine->step()) return JNI_FALSE;

    float out_buf[kOutFloats];
    std::memcpy(out_buf, engine->logits_buf.data(), kNumClasses * sizeof(float));
    out_buf[kNumClasses] = vx;
    out_buf[kNumClasses + 1] = vy;
    out_buf[kNumClasses + 2] = c3;
    out_buf[kNumClasses + 3] = c8;
    out_buf[kNumClasses + 4] = energy;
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
