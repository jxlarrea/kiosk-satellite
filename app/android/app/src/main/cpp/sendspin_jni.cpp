// JNI bridge between the Kotlin NativeSendspinSession shell and sendspin-cpp.
//
// Threading model: SendspinClient::loop() and role state setters run on
// loop_thread, woken immediately via queue_cv when work is posted. Audio
// playback progress (notify_audio_played) and controller commands are
// thread-safe in sendspin-cpp and run directly on their calling threads.

#include <jni.h>
#include <android/log.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstring>
#include <functional>
#include <memory>
#include <mutex>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <thread>
#include <vector>

#include "sendspin/artwork_role.h"
#include "sendspin/client.h"
#include "sendspin/controller_role.h"
#include "sendspin/metadata_role.h"
#include "sendspin/player_role.h"

namespace {

constexpr const char* TAG = "sendspin-cpp";

JavaVM* g_vm = nullptr;

// ---------------------------------------------------------------------------
// Per-thread JNIEnv attachment with automatic detach at thread exit.
// ---------------------------------------------------------------------------

pthread_key_t g_env_key;

void detach_thread(void* /*unused*/) {
    if (g_vm != nullptr) {
        g_vm->DetachCurrentThread();
    }
}

JNIEnv* get_env() {
    JNIEnv* env = nullptr;
    if (g_vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) == JNI_OK) {
        return env;
    }
    JavaVMAttachArgs args{JNI_VERSION_1_6, "sendspin-native", nullptr};
    if (g_vm->AttachCurrentThread(&env, &args) != JNI_OK) {
        return nullptr;
    }
    pthread_setspecific(g_env_key, env);
    return env;
}

bool clear_exception(JNIEnv* env) {
    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
        return true;
    }
    return false;
}

bool all_zero(const uint8_t* data, size_t length) {
    for (size_t i = 0; i < length; ++i) {
        if (data[i] != 0) return false;
    }
    return true;
}

// ---------------------------------------------------------------------------
// stderr -> logcat pump. sendspin-cpp's host logging writes to stderr, which
// Android discards. A pipe spliced over fd 2 recovers it once per process.
// ---------------------------------------------------------------------------

std::once_flag g_stderr_pump_once;

void start_stderr_pump() {
    std::call_once(g_stderr_pump_once, [] {
        int fds[2];
        if (pipe(fds) != 0) return;
        // Line-buffer stderr so each SS_LOG line arrives whole.
        setvbuf(stderr, nullptr, _IOLBF, 0);
        dup2(fds[1], STDERR_FILENO);
        close(fds[1]);
        int read_fd = fds[0];
        std::thread([read_fd] {
            char buf[1024];
            std::string pending;
            ssize_t n;
            while ((n = read(read_fd, buf, sizeof(buf))) > 0) {
                pending.append(buf, static_cast<size_t>(n));
                size_t pos;
                while ((pos = pending.find('\n')) != std::string::npos) {
                    std::string line = pending.substr(0, pos);
                    pending.erase(0, pos + 1);
                    if (line.empty()) continue;
                    // Host log lines start with "<severity> <tag>: ".
                    int prio = ANDROID_LOG_INFO;
                    if (line.size() >= 2 && line[1] == ' ') {
                        if (line[0] == 'E') prio = ANDROID_LOG_ERROR;
                        else if (line[0] == 'W') prio = ANDROID_LOG_WARN;
                        else if (line[0] == 'D') prio = ANDROID_LOG_DEBUG;
                        else if (line[0] == 'V') prio = ANDROID_LOG_VERBOSE;
                    }
                    __android_log_write(prio, TAG, line.c_str());
                }
            }
        }).detach();
    });
}

// ---------------------------------------------------------------------------
// File-backed SendspinPersistenceProvider (X25519 keypair, pairing records
// and output delay). Invoked exclusively on the Sendspin main loop thread.
// ---------------------------------------------------------------------------

class FileBlobPersistence final : public sendspin::SendspinPersistenceProvider {
public:
    void set_dir(std::string dir) {
        this->dir_ = std::move(dir);
        if (!this->dir_.empty()) {
            mkdir(this->dir_.c_str(), 0700);
        }
    }

    std::optional<size_t> read_blob(std::string_view key, std::span<uint8_t> out) override {
        std::string path = path_for(key);
        if (path.empty()) return std::nullopt;
        int fd = open(path.c_str(), O_RDONLY | O_CLOEXEC);
        if (fd < 0) return std::nullopt;
        struct stat st {};
        if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size < 0 ||
            static_cast<size_t>(st.st_size) > out.size()) {
            close(fd);
            return std::nullopt;
        }
        auto expected = static_cast<size_t>(st.st_size);
        size_t total = 0;
        while (total < expected) {
            ssize_t n = read(fd, out.data() + total, expected - total);
            if (n <= 0) {
                close(fd);
                return std::nullopt;
            }
            total += static_cast<size_t>(n);
        }
        close(fd);
        return total;
    }

    bool write_blob(std::string_view key, std::span<const uint8_t> data) override {
        std::string path = path_for(key);
        if (path.empty()) return false;
        mkdir(this->dir_.c_str(), 0700);
        std::string tmp = path + ".tmp";
        int fd = open(tmp.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
        if (fd < 0) return false;
        size_t total = 0;
        while (total < data.size()) {
            ssize_t n = write(fd, data.data() + total, data.size() - total);
            if (n <= 0) {
                close(fd);
                unlink(tmp.c_str());
                return false;
            }
            total += static_cast<size_t>(n);
        }
        if (fsync(fd) != 0) {
            close(fd);
            unlink(tmp.c_str());
            return false;
        }
        close(fd);
        if (rename(tmp.c_str(), path.c_str()) != 0) {
            unlink(tmp.c_str());
            return false;
        }
        if (key != "output_delay") {
            this->dirty_ = true;
        }
        return true;
    }

    bool take_dirty() {
        bool dirty = this->dirty_;
        this->dirty_ = false;
        return dirty;
    }

private:
    std::string path_for(std::string_view key) const {
        if (this->dir_.empty() || key.empty() || key.size() > 32) return {};
        for (char c : key) {
            bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                      (c >= '0' && c <= '9') || c == '_' || c == '-';
            if (!ok) return {};
        }
        std::string out;
        out.reserve(this->dir_.size() + 1 + key.size());
        out.append(this->dir_);
        out.push_back('/');
        out.append(key.data(), key.size());
        return out;
    }

    std::string dir_;
    bool dirty_ = false;
};

// ---------------------------------------------------------------------------
// Command <-> string mapping (stable across library enum reordering).
// ---------------------------------------------------------------------------

const std::pair<const char*, sendspin::SendspinControllerCommand> kCommands[] = {
    {"play", sendspin::SendspinControllerCommand::PLAY},
    {"pause", sendspin::SendspinControllerCommand::PAUSE},
    {"stop", sendspin::SendspinControllerCommand::STOP},
    {"next", sendspin::SendspinControllerCommand::NEXT},
    {"previous", sendspin::SendspinControllerCommand::PREVIOUS},
    {"volume", sendspin::SendspinControllerCommand::VOLUME},
    {"mute", sendspin::SendspinControllerCommand::MUTE},
    {"repeat_off", sendspin::SendspinControllerCommand::REPEAT_OFF},
    {"repeat_one", sendspin::SendspinControllerCommand::REPEAT_ONE},
    {"repeat_all", sendspin::SendspinControllerCommand::REPEAT_ALL},
    {"shuffle", sendspin::SendspinControllerCommand::SHUFFLE},
    {"unshuffle", sendspin::SendspinControllerCommand::UNSHUFFLE},
    {"switch", sendspin::SendspinControllerCommand::SWITCH},
    {"seek", sendspin::SendspinControllerCommand::SEEK},
    {"seek_relative", sendspin::SendspinControllerCommand::SEEK_RELATIVE},
};

const char* command_name(sendspin::SendspinControllerCommand cmd) {
    for (const auto& [name, value] : kCommands) {
        if (value == cmd) return name;
    }
    return nullptr;
}

std::optional<sendspin::SendspinControllerCommand> command_value(const char* name) {
    for (const auto& [n, value] : kCommands) {
        if (std::strcmp(n, name) == 0) return value;
    }
    return std::nullopt;
}

// ---------------------------------------------------------------------------
// Bridge
// ---------------------------------------------------------------------------

class Bridge final : public sendspin::PlayerRoleListener,
                     public sendspin::MetadataRoleListener,
                     public sendspin::ArtworkRoleListener,
                     public sendspin::ControllerRoleListener,
                     public sendspin::SendspinClientListener,
                     public sendspin::SendspinNetworkProvider {
public:
    FileBlobPersistence persistence;
    std::unique_ptr<sendspin::SendspinClient> client;
    sendspin::PlayerRole* player = nullptr;
    sendspin::ControllerRole* controller = nullptr;
    sendspin::MetadataRole* metadata = nullptr;

    jobject callbacks = nullptr;       // global ref
    jobject pcm_buffer_ref = nullptr;  // global ref to reusable direct ByteBuffer
    uint8_t* pcm_staging = nullptr;
    size_t pcm_capacity = 0;

    std::string client_id;
    std::string pairing_token;

    jmethodID mid_audio_write = nullptr;
    jmethodID mid_audio_start = nullptr;
    jmethodID mid_stream_start = nullptr;
    jmethodID mid_stream_end = nullptr;
    jmethodID mid_volume_changed = nullptr;
    jmethodID mid_mute_changed = nullptr;
    jmethodID mid_static_delay_changed = nullptr;
    jmethodID mid_metadata = nullptr;
    jmethodID mid_artwork = nullptr;
    jmethodID mid_group_update = nullptr;
    jmethodID mid_controller_state = nullptr;
    jmethodID mid_time_sync = nullptr;
    jmethodID mid_connection_changed = nullptr;
    jmethodID mid_persistence_changed = nullptr;
    jmethodID mid_request_high_perf = nullptr;
    jmethodID mid_release_high_perf = nullptr;

    std::thread loop_thread;
    std::atomic<bool> running{false};
    std::mutex queue_mutex;
    std::condition_variable queue_cv;
    std::vector<std::function<void()>> queue;

    std::atomic<bool> network_ready{true};
    std::atomic<bool> connected{false};
    std::atomic<bool> paired{false};
    std::atomic<bool> time_synced{false};
    std::atomic<bool> stream_active{false};
    std::atomic<int> progress_ms{0};
    std::atomic<int> duration_ms{0};

    // The stream's first music, as opposed to the library's silence. Cold
    // streams open with priming zeros and gap fill from one static silence
    // buffer while decoded audio comes from the decode buffer. Keeping that
    // static silence pointer latched across mid-stream restarts avoids mistaking
    // a silent decoded intro chunk for engine gap fill.
    std::atomic<bool> audio_start_pending{false};
    std::atomic<const uint8_t*> silence_buffer{nullptr};
    std::atomic<uint64_t> expected_format_key{0};
    std::atomic<uint64_t> last_write_format_key{0};

    static uint64_t pack_format_key(int sr, int ch, int out_bits) {
        return (static_cast<uint64_t>(static_cast<uint32_t>(sr)) << 16) |
               (static_cast<uint64_t>(static_cast<uint8_t>(ch)) << 8) |
               static_cast<uint64_t>(static_cast<uint8_t>(out_bits));
    }

    // The server's latest progress report, with Music Assistant's resume skew
    // taken out. Music Assistant 2.10 falls back to a stop on pause and, on
    // resume, extrapolates its retained elapsed time across the whole stopped
    // span, so the report lands that far ahead of the audio. Every later
    // report for the track carries the same skew until a seek or a new track
    // re-anchors it. Touched only on the loop thread.
    struct Report {
        uint32_t raw;       // track_progress as received
        uint32_t progress;  // raw minus skew_ms
        uint32_t duration;
        uint32_t speed;
        int64_t timestamp;  // server time, kept in step with the library
        std::string title;
    };
    mutable std::mutex report_mutex;
    std::optional<Report> report;
    uint32_t skew_ms = 0;

    // The server's latest cover, encoded, for a kiosk that cannot load the
    // metadata's artwork_url. Only the shown frame is kept: the decode thread
    // fills `art_next` and the display swaps it in at the server timestamp.
    // Dart pulls the bytes by sequence number, and only when it needs them.
    std::mutex art_mutex;
    std::vector<uint8_t> art_next;
    std::vector<uint8_t> art_frame;
    int32_t art_seq = 0;

    // Frame numbers never repeat while the app runs: Dart keeps covers by
    // number for as long, and a session that counted from 1 again got an
    // earlier session's cover for its own (issue #1393).
    static int32_t next_art_seq() {
        static std::atomic<int32_t> counter{0};
        return ++counter;
    }
    int64_t paused_at_us = 0;  // client clock, when the last paused report landed

    // How far a resume may land from the paused position and still be taken
    // as is: Music Assistant restarts from its last committed elapsed time,
    // which trails the pause report by a second or two.
    static constexpr int64_t RESUME_BEHIND_MS = 8000;
    static constexpr int64_t RESUME_AHEAD_MS = 3000;

    static int64_t client_now_us() {
        return sendspin::SendspinClient::now_us();
    }

    uint32_t track_report(const sendspin::TrackMetadata& md) {
        std::lock_guard<std::mutex> lock(this->report_mutex);
        if (!md.progress) {
            this->report.reset();
            return 0;
        }
        const auto& p = *md.progress;
        std::string title(md.title.value_or(std::string_view{}));
        auto& last = this->report;
        if (last && last->raw == p.track_progress && last->speed == p.playback_speed &&
            last->duration == p.track_duration && last->title == title) {
            // A title or artwork delta re-sends the same progress. The library
            // still restamps it, so follow suit.
            last->timestamp = md.timestamp;
            return last->progress;
        }
        bool same_track = last && last->title == title && last->duration == p.track_duration;
        int64_t now_us = client_now_us();
        if (same_track && last->speed == 0 && p.playback_speed > 0) {
            int64_t paused = last->progress;
            int64_t gap_ms = (now_us - this->paused_at_us) / 1000;
            int64_t raw = p.track_progress;
            auto near_pause = [paused](int64_t pos) {
                return pos >= paused - RESUME_BEHIND_MS && pos <= paused + RESUME_AHEAD_MS;
            };
            this->skew_ms = 0;
            if (!near_pause(raw) && raw >= gap_ms && near_pause(raw - gap_ms)) {
                this->skew_ms = static_cast<uint32_t>(gap_ms);
                __android_log_print(ANDROID_LOG_INFO, TAG,
                                    "resume progress %lld ms counts the %lld ms pause, using %lld ms",
                                    static_cast<long long>(raw), static_cast<long long>(gap_ms),
                                    static_cast<long long>(raw - gap_ms));
            }
        } else if (!(same_track && last->speed > 0 && p.playback_speed == 0)) {
            // Only the pause report repeats the skew of the resume before it.
            this->skew_ms = 0;
        }
        uint32_t progress = p.track_progress > this->skew_ms ? p.track_progress - this->skew_ms : 0;
        if (p.playback_speed == 0) this->paused_at_us = now_us;
        last = Report{p.track_progress, progress,    p.track_duration,
                      p.playback_speed, md.timestamp, std::move(title)};
        return progress;
    }

    int corrected_progress_ms_locked(const Report& r) const {
        int64_t calculated = r.progress;
        int64_t client_target = r.speed != 0 ? this->client->get_client_time(r.timestamp) : 0;
        if (client_target != 0) {
            calculated +=
                (client_now_us() - client_target) * static_cast<int64_t>(r.speed) / 1'000'000;
        }
        if (r.duration != 0) calculated = std::min(calculated, static_cast<int64_t>(r.duration));
        return static_cast<int>(std::max(calculated, static_cast<int64_t>(0)));
    }

    // MetadataRole::get_track_progress_ms() on the corrected report.
    int corrected_progress_ms() const {
        std::lock_guard<std::mutex> lock(this->report_mutex);
        if (!this->report) return 0;
        return this->corrected_progress_ms_locked(*this->report);
    }

    // Live track progress computed on demand when Kotlin asks for it rather
    // than 100 times per second on loop_thread.
    int live_progress_ms() {
        if (this->metadata == nullptr) {
            return this->progress_ms.load(std::memory_order_relaxed);
        }
        const bool active = this->stream_active.load(std::memory_order_relaxed);
        std::lock_guard<std::mutex> lock(this->report_mutex);
        if (this->report && (active || this->report->speed != 0)) {
            int val = this->corrected_progress_ms_locked(*this->report);
            this->progress_ms.store(val, std::memory_order_relaxed);
            return val;
        }
        return this->progress_ms.load(std::memory_order_relaxed);
    }

    void post(std::function<void()> fn) {
        {
            std::lock_guard<std::mutex> lock(this->queue_mutex);
            this->queue.push_back(std::move(fn));
        }
        this->queue_cv.notify_one();
    }

    void run_loop() {
        bool last_connected = false;
        bool last_paired = false;
        std::string last_server_name;
        while (this->running.load(std::memory_order_acquire)) {
            std::vector<std::function<void()>> pending;
            {
                std::lock_guard<std::mutex> lock(this->queue_mutex);
                pending.swap(this->queue);
            }
            for (auto& fn : pending) fn();

            this->client->loop();

            // Read is_paired() before is_connected() so a true connected state
            // always reflects the active session's pairing status.
            bool now_paired = this->client->is_paired();
            bool now_connected = this->client->is_connected();
            bool now_synced = this->client->is_time_synced();
            bool now_active = this->stream_active.load(std::memory_order_relaxed);
            this->connected.store(now_connected, std::memory_order_relaxed);
            this->paired.store(now_connected && now_paired, std::memory_order_relaxed);
            this->time_synced.store(now_synced, std::memory_order_relaxed);
            if (this->metadata != nullptr && now_active) {
                this->duration_ms.store(static_cast<int>(this->metadata->get_track_duration_ms()),
                                        std::memory_order_relaxed);
            }
            if (!now_connected) {
                if (last_connected) {
                    last_connected = false;
                    last_paired = false;
                    last_server_name.clear();
                    JNIEnv* env = get_env();
                    if (env != nullptr) {
                        env->CallVoidMethod(this->callbacks, this->mid_connection_changed,
                                            JNI_FALSE, JNI_FALSE, nullptr);
                        clear_exception(env);
                    }
                }
            } else {
                // server_information() can lag is_connected() by one loop() tick,
                // so poll it while connected and emit again once the name arrives.
                auto info = this->client->server_information();
                std::string_view current_name =
                    info ? std::string_view(info->name) : std::string_view{};
                if (!last_connected || now_paired != last_paired ||
                    (!current_name.empty() && current_name != last_server_name)) {
                    last_connected = true;
                    last_paired = now_paired;
                    if (!current_name.empty()) last_server_name.assign(current_name);
                    JNIEnv* env = get_env();
                    if (env != nullptr) {
                        jstring server_name = last_server_name.empty()
                                                  ? nullptr
                                                  : env->NewStringUTF(last_server_name.c_str());
                        env->CallVoidMethod(this->callbacks, this->mid_connection_changed,
                                            JNI_TRUE, static_cast<jboolean>(now_paired),
                                            server_name);
                        clear_exception(env);
                        if (server_name != nullptr) env->DeleteLocalRef(server_name);
                    }
                }
            }
            if (this->persistence.take_dirty() && this->mid_persistence_changed != nullptr) {
                JNIEnv* env = get_env();
                if (env != nullptr) {
                    env->CallVoidMethod(this->callbacks, this->mid_persistence_changed);
                    clear_exception(env);
                }
            }

            // Socket I/O, time sync bursts and audio decode/sync run on their
            // own threads (SsProto and SsSync). Stay at 10 ms here only while
            // syncing clocks or waiting for a stream's first music frame, and
            // relax to 50 ms during steady-state playback (100 ms disconnected).
            const bool starting_audio =
                now_active && this->audio_start_pending.load(std::memory_order_relaxed);
            const int sleep_ms =
                !now_connected ? 100 : ((!now_synced || starting_audio) ? 10 : 50);
            std::unique_lock<std::mutex> lock(this->queue_mutex);
            this->queue_cv.wait_for(
                lock, std::chrono::milliseconds(sleep_ms), [this] {
                    return !this->running.load(std::memory_order_acquire) || !this->queue.empty();
                });
        }
    }

    // --- PlayerRoleListener -------------------------------------------------

    size_t on_audio_output(std::span<const uint8_t> pcm, const sendspin::AudioFormat& format,
                           uint32_t timeout_ms) override {
        if (pcm.empty() || format.channels == 0 || this->pcm_staging == nullptr) return 0;
        const size_t in_bytes_per_sample = format.bits_per_sample / 8;
        if (in_bytes_per_sample != 2 && in_bytes_per_sample != 3 && in_bytes_per_sample != 4) {
            return 0;
        }
        JNIEnv* env = get_env();
        if (env == nullptr) return 0;

        // Unpack 24-bit packed LE into 32-bit signed LE (Q31 / ENCODING_PCM_32BIT)
        // so AudioTrack, Equalizer and TrackTap run one 32-bit path without
        // allocating a per-call DirectByteBuffer.
        const int out_bits = format.bits_per_sample == 24 ? 32 : format.bits_per_sample;
        const uint64_t write_key = pack_format_key(
            static_cast<int>(format.sample_rate), static_cast<int>(format.channels), out_bits);
        const uint64_t prev_write_key =
            this->last_write_format_key.exchange(write_key, std::memory_order_acq_rel);
        if (prev_write_key != 0 && prev_write_key != write_key) {
            // SyncTask can decode a mid-stream codec header before loop_thread
            // wakes from its 50 ms idle sleep to deliver on_stream_start.
            this->expected_format_key.store(write_key, std::memory_order_release);
            this->audio_start_pending.store(true, std::memory_order_release);
            this->queue_cv.notify_one();
        }

        const uint64_t expected_key = this->expected_format_key.load(std::memory_order_acquire);
        const bool format_matches_stream = (expected_key == 0 || expected_key == write_key);
        bool notify_music_start = false;
        if (format_matches_stream && this->audio_start_pending.load(std::memory_order_acquire)) {
            const uint8_t* silence = this->silence_buffer.load(std::memory_order_acquire);
            if (silence == nullptr && pcm.size() <= 1024 && all_zero(pcm.data(), pcm.size())) {
                this->silence_buffer.store(pcm.data(), std::memory_order_release);
            } else if (pcm.data() != silence) {
                notify_music_start = true;
                env->CallVoidMethod(this->callbacks, this->mid_audio_start);
                clear_exception(env);
            }
        }

        const size_t out_bytes_per_sample = static_cast<size_t>(out_bits / 8);
        const size_t in_frame_bytes = static_cast<size_t>(format.channels) * in_bytes_per_sample;
        const size_t out_frame_bytes = static_cast<size_t>(format.channels) * out_bytes_per_sample;
        size_t max_frames = this->pcm_capacity / out_frame_bytes;
        if (!this->audio_start_pending.load(std::memory_order_relaxed) && format.sample_rate > 0) {
            // Once AudioTrack is primed, each non-blocking write accepts about
            // timeout_ms of audio. Capping staged slices avoids re-copying and
            // re-unpacking the tail of 4096-frame FLAC blocks 3-4 times, while
            // SyncTask loops immediately with zero sleep whenever written > 0.
            const size_t slice_frames = std::max<size_t>(
                1536,
                (static_cast<size_t>(format.sample_rate) *
                 (static_cast<size_t>(timeout_ms) + 15)) /
                    1000);
            max_frames = std::min(max_frames, slice_frames);
        }
        const size_t frames = std::min(pcm.size() / in_frame_bytes, max_frames);
        if (frames == 0) return 0;

        const size_t out_bytes = frames * out_frame_bytes;
        if (in_bytes_per_sample == 3) {
            const size_t samples = frames * static_cast<size_t>(format.channels);
            const uint8_t* src = pcm.data();
            uint8_t* dst = this->pcm_staging;
            for (size_t i = 0; i < samples; ++i) {
                dst[0] = 0;
                dst[1] = src[0];
                dst[2] = src[1];
                dst[3] = src[2];
                src += 3;
                dst += 4;
            }
        } else {
            std::memcpy(this->pcm_staging, pcm.data(), out_bytes);
        }

        jint written = env->CallIntMethod(
            this->callbacks, this->mid_audio_write, static_cast<jint>(out_bytes),
            static_cast<jint>(format.sample_rate), static_cast<jint>(format.channels),
            static_cast<jint>(out_bits), static_cast<jint>(timeout_ms));
        if (clear_exception(env) || written <= 0) return 0;
        if (notify_music_start) {
            this->audio_start_pending.store(false, std::memory_order_release);
        }
        const size_t written_frames =
            std::min(static_cast<size_t>(written) / out_frame_bytes, frames);
        return written_frames * in_frame_bytes;
    }

    void on_stream_start() override {
        const auto info = this->player->stream_info();
        const int sr = info && info->sample_rate > 0 ? static_cast<int>(info->sample_rate) : 48000;
        const int ch = info && info->channels > 0 ? static_cast<int>(info->channels) : 2;
        const int bd = info && info->bit_depth > 0 ? static_cast<int>(info->bit_depth) : 16;
        const int out_bits = bd == 24 ? 32 : bd;
        this->expected_format_key.store(pack_format_key(sr, ch, out_bits),
                                        std::memory_order_release);
        this->stream_active.store(true, std::memory_order_release);
        this->audio_start_pending.store(true, std::memory_order_release);
        this->queue_cv.notify_one();
        JNIEnv* env = get_env();
        if (env == nullptr) return;
        env->CallVoidMethod(this->callbacks, this->mid_stream_start, static_cast<jint>(sr),
                            static_cast<jint>(ch), static_cast<jint>(bd));
        clear_exception(env);
    }

    void on_stream_end() override {
        if (this->metadata != nullptr) {
            this->progress_ms.store(this->corrected_progress_ms(), std::memory_order_relaxed);
        }
        this->stream_active.store(false, std::memory_order_release);
        this->expected_format_key.store(0, std::memory_order_release);
        this->last_write_format_key.store(0, std::memory_order_release);
        this->audio_start_pending.store(false, std::memory_order_release);
        JNIEnv* env = get_env();
        if (env == nullptr) return;
        env->CallVoidMethod(this->callbacks, this->mid_stream_end);
        clear_exception(env);
    }

    void on_volume_changed(uint8_t volume) override {
        JNIEnv* env = get_env();
        if (env == nullptr) return;
        env->CallVoidMethod(this->callbacks, this->mid_volume_changed,
                            static_cast<jint>(volume));
        clear_exception(env);
    }

    void on_mute_changed(bool muted) override {
        JNIEnv* env = get_env();
        if (env == nullptr) return;
        env->CallVoidMethod(this->callbacks, this->mid_mute_changed,
                            static_cast<jboolean>(muted));
        clear_exception(env);
    }

    void on_output_delay_changed(uint16_t delay_ms) override {
        JNIEnv* env = get_env();
        if (env == nullptr) return;
        env->CallVoidMethod(this->callbacks, this->mid_static_delay_changed,
                            static_cast<jint>(delay_ms));
        clear_exception(env);
    }

    // --- MetadataRoleListener ----------------------------------------------

    void on_track_metadata(const sendspin::TrackMetadata& md) override {
        const uint32_t report_progress = this->track_report(md);
        if (md.progress) {
            this->progress_ms.store(this->corrected_progress_ms(), std::memory_order_relaxed);
            this->duration_ms.store(static_cast<int>(md.progress->track_duration),
                                    std::memory_order_relaxed);
        }
        JNIEnv* env = get_env();
        if (env == nullptr) return;
        jstring title = to_jstring(env, md.title);
        jstring artist = to_jstring(env, md.artist);
        jstring album = to_jstring(env, md.album);
        jstring album_artist = to_jstring(env, md.album_artist);
        jstring artwork_url = to_jstring(env, md.artwork_url);
        jint year = md.year ? static_cast<jint>(*md.year) : -1;
        jint track = md.track ? static_cast<jint>(*md.track) : -1;
        jlong progress = md.progress ? static_cast<jlong>(report_progress) : -1;
        jlong duration = md.progress ? static_cast<jlong>(md.progress->track_duration) : -1;
        env->CallVoidMethod(this->callbacks, this->mid_metadata, title, artist, album,
                            album_artist, artwork_url, year, track, progress, duration,
                            static_cast<jlong>(md.timestamp));
        clear_exception(env);
        for (jstring s : {title, artist, album, album_artist, artwork_url}) {
            if (s != nullptr) env->DeleteLocalRef(s);
        }
    }

    void on_metadata_clear() override {
        {
            std::lock_guard<std::mutex> lock(this->report_mutex);
            this->report.reset();
        }
        this->progress_ms.store(0, std::memory_order_relaxed);
        this->duration_ms.store(0, std::memory_order_relaxed);
    }

    // --- ArtworkRoleListener -----------------------------------------------

    void on_image_decode(uint8_t slot, const uint8_t* data, size_t length,
                         sendspin::SendspinImageFormat /*format*/) override {
        if (slot != 0) return;
        std::lock_guard<std::mutex> lock(this->art_mutex);
        this->art_next.assign(data, data + length);
    }

    void on_image_display(uint8_t slot, uint32_t /*lateness_ms*/) override {
        if (slot != 0) return;
        int32_t seq;
        {
            std::lock_guard<std::mutex> lock(this->art_mutex);
            // A display with no decode since the last one shows the frame
            // already up. Swapping would empty it under its number.
            if (this->art_next.empty()) return;
            this->art_frame = std::move(this->art_next);
            this->art_next = {};
            seq = this->art_seq = next_art_seq();
        }
        this->notify_artwork(seq);
    }

    void on_image_clear(uint8_t slot) override {
        if (slot != 0) return;
        {
            std::lock_guard<std::mutex> lock(this->art_mutex);
            this->art_frame = {};
            this->art_next = {};
            this->art_seq = next_art_seq();
        }
        this->notify_artwork(0);
    }

    // [seq] names the frame now shown, 0 when there is none.
    void notify_artwork(int32_t seq) {
        JNIEnv* env = get_env();
        if (env == nullptr) return;
        env->CallVoidMethod(this->callbacks, this->mid_artwork, static_cast<jint>(seq));
        clear_exception(env);
    }

    // --- ControllerRoleListener --------------------------------------------

    void on_controller_state(const sendspin::ServerStateControllerObject& state) override {
        JNIEnv* env = get_env();
        if (env == nullptr) return;
        std::string commands;
        for (const auto& cmd : state.supported_commands) {
            const char* name = command_name(cmd);
            if (name == nullptr) continue;
            if (!commands.empty()) commands.push_back(',');
            commands.append(name);
        }
        jstring commands_str = env->NewStringUTF(commands.c_str());
        const char* repeat = state.repeat == sendspin::SendspinRepeatMode::ONE   ? "one"
                             : state.repeat == sendspin::SendspinRepeatMode::ALL ? "all"
                                                                                 : "off";
        jstring repeat_str = env->NewStringUTF(repeat);
        jlong seek_max = state.seek_max_ms ? static_cast<jlong>(*state.seek_max_ms) : -1;
        env->CallVoidMethod(this->callbacks, this->mid_controller_state, commands_str,
                            static_cast<jint>(state.volume),
                            static_cast<jboolean>(state.muted), repeat_str,
                            static_cast<jboolean>(state.shuffle), seek_max);
        clear_exception(env);
        env->DeleteLocalRef(commands_str);
        env->DeleteLocalRef(repeat_str);
    }

    // --- SendspinClientListener --------------------------------------------

    void on_group_state(const sendspin::GroupState& group) override {
        JNIEnv* env = get_env();
        if (env == nullptr) return;
        jint playback = -1;
        if (group.playback_state) {
            playback = *group.playback_state == sendspin::SendspinPlaybackState::PLAYING ? 1 : 0;
        }
        jstring group_id = to_jstring(env, group.group_id);
        jstring group_name = to_jstring(env, group.group_name);
        env->CallVoidMethod(this->callbacks, this->mid_group_update, playback, group_id,
                            group_name);
        clear_exception(env);
        if (group_id != nullptr) env->DeleteLocalRef(group_id);
        if (group_name != nullptr) env->DeleteLocalRef(group_name);
    }

    void on_time_sync_updated(float error) override {
        JNIEnv* env = get_env();
        if (env == nullptr) return;
        env->CallVoidMethod(this->callbacks, this->mid_time_sync, static_cast<jfloat>(error));
        clear_exception(env);
    }

    void on_request_high_performance() override {
        JNIEnv* env = get_env();
        if (env == nullptr) return;
        env->CallVoidMethod(this->callbacks, this->mid_request_high_perf);
        clear_exception(env);
    }

    void on_release_high_performance() override {
        JNIEnv* env = get_env();
        if (env == nullptr) return;
        env->CallVoidMethod(this->callbacks, this->mid_release_high_perf);
        clear_exception(env);
    }

    // --- SendspinNetworkProvider -------------------------------------------

    bool is_network_ready() override {
        return this->network_ready.load(std::memory_order_relaxed);
    }

private:
    static jstring to_jstring(JNIEnv* env, const std::optional<std::string_view>& s) {
        if (!s) return nullptr;
        std::string copy(*s);
        return env->NewStringUTF(copy.c_str());
    }
};

Bridge* bridge_from(jlong handle) {
    return reinterpret_cast<Bridge*>(handle);
}

jmethodID require_method(JNIEnv* env, jclass cls, const char* name, const char* sig) {
    jmethodID mid = env->GetMethodID(cls, name, sig);
    if (mid == nullptr) {
        // Clear the pending NoSuchMethodError: returning to Java with it
        // pending aborts the runtime. nativeCreate fails soft instead.
        clear_exception(env);
        __android_log_print(ANDROID_LOG_ERROR, TAG, "Missing callback method %s%s", name, sig);
    }
    return mid;
}

std::string jstring_to_string(JNIEnv* env, jstring s) {
    if (s == nullptr) return {};
    const char* chars = env->GetStringUTFChars(s, nullptr);
    std::string out = chars != nullptr ? chars : "";
    if (chars != nullptr) env->ReleaseStringUTFChars(s, chars);
    return out;
}

}  // namespace

extern "C" JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM* vm, void* /*reserved*/) {
    g_vm = vm;
    pthread_key_create(&g_env_key, detach_thread);
    return JNI_VERSION_1_6;
}

extern "C" JNIEXPORT jlong JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeCreate(
    JNIEnv* env, jobject /*thiz*/, jobject callbacks, jstring persistence_dir, jobject pcm_buffer,
    jstring name, jstring product_name, jstring manufacturer, jstring software_version,
    jint audio_buffer_capacity, jint fixed_delay_us, jint initial_static_delay_ms,
    jintArray formats, jint artwork_size, jboolean unpaired_access_enabled) {
    start_stderr_pump();

    if (callbacks == nullptr || pcm_buffer == nullptr) return 0;
    auto* staging_addr = static_cast<uint8_t*>(env->GetDirectBufferAddress(pcm_buffer));
    jlong staging_cap = env->GetDirectBufferCapacity(pcm_buffer);
    if (staging_addr == nullptr || staging_cap <= 0) {
        __android_log_write(ANDROID_LOG_ERROR, TAG, "Invalid direct PCM staging buffer");
        return 0;
    }

    auto bridge = std::make_unique<Bridge>();

    jclass cls = env->GetObjectClass(callbacks);
    bridge->mid_audio_write = require_method(env, cls, "onAudioWrite", "(IIIII)I");
    bridge->mid_audio_start = require_method(env, cls, "onAudioStart", "()V");
    bridge->mid_stream_start = require_method(env, cls, "onStreamStart", "(III)V");
    bridge->mid_stream_end = require_method(env, cls, "onStreamEnd", "()V");
    bridge->mid_volume_changed = require_method(env, cls, "onVolumeChanged", "(I)V");
    bridge->mid_mute_changed = require_method(env, cls, "onMuteChanged", "(Z)V");
    bridge->mid_static_delay_changed = require_method(env, cls, "onStaticDelayChanged", "(I)V");
    bridge->mid_metadata = require_method(
        env, cls, "onMetadata",
        "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;"
        "Ljava/lang/String;IIJJJ)V");
    bridge->mid_artwork = require_method(env, cls, "onArtwork", "(I)V");
    bridge->mid_group_update =
        require_method(env, cls, "onGroupUpdate", "(ILjava/lang/String;Ljava/lang/String;)V");
    bridge->mid_controller_state = require_method(
        env, cls, "onControllerState", "(Ljava/lang/String;IZLjava/lang/String;ZJ)V");
    bridge->mid_time_sync = require_method(env, cls, "onTimeSyncUpdated", "(F)V");
    bridge->mid_connection_changed =
        require_method(env, cls, "onConnectionChanged", "(ZZLjava/lang/String;)V");
    bridge->mid_persistence_changed = require_method(env, cls, "onPersistenceChanged", "()V");
    bridge->mid_request_high_perf = require_method(env, cls, "onRequestHighPerformance", "()V");
    bridge->mid_release_high_perf = require_method(env, cls, "onReleaseHighPerformance", "()V");
    env->DeleteLocalRef(cls);

    if (bridge->mid_audio_write == nullptr || bridge->mid_stream_start == nullptr) {
        return 0;
    }
    bridge->callbacks = env->NewGlobalRef(callbacks);
    bridge->pcm_buffer_ref = env->NewGlobalRef(pcm_buffer);
    bridge->pcm_staging = staging_addr;
    bridge->pcm_capacity = static_cast<size_t>(staging_cap);
    bridge->persistence.set_dir(jstring_to_string(env, persistence_dir));

    sendspin::SendspinClientConfig config;
    config.name = jstring_to_string(env, name);
    config.product_name = jstring_to_string(env, product_name);
    config.manufacturer = jstring_to_string(env, manufacturer);
    config.software_version = jstring_to_string(env, software_version);
    // Outbound-only: Kiosk Satellite dials the discovered or configured
    // Sendspin server via connect_to(), so no inbound WebSocket server or
    // listening port is needed.
    config.accept_inbound_connections = false;
    bridge->client = std::make_unique<sendspin::SendspinClient>(std::move(config));

    sendspin::PlayerRoleConfig player_config;
    jsize formats_len = env->GetArrayLength(formats);
    jint* formats_data = env->GetIntArrayElements(formats, nullptr);
    for (jsize i = 0; i + 3 < formats_len; i += 4) {
        sendspin::AudioSupportedFormatObject fmt;
        switch (formats_data[i]) {
            case 0: fmt.codec = sendspin::SendspinCodecFormat::FLAC; break;
            case 1: fmt.codec = sendspin::SendspinCodecFormat::OPUS; break;
            default: fmt.codec = sendspin::SendspinCodecFormat::PCM; break;
        }
        fmt.channels = static_cast<uint8_t>(formats_data[i + 1]);
        fmt.sample_rate = static_cast<uint32_t>(formats_data[i + 2]);
        fmt.bit_depth = static_cast<uint8_t>(formats_data[i + 3]);
        player_config.audio_formats.push_back(fmt);
    }
    env->ReleaseIntArrayElements(formats, formats_data, JNI_ABORT);
    player_config.audio_buffer_capacity = static_cast<size_t>(audio_buffer_capacity);
    player_config.fixed_delay_us = fixed_delay_us;
    player_config.initial_output_delay_ms = static_cast<uint16_t>(initial_static_delay_ms);

    bridge->player = &bridge->client->add_player(std::move(player_config));
    bridge->controller = &bridge->client->add_controller();
    bridge->metadata = &bridge->client->add_metadata();

    // One album channel, square, sized by the shell to the screen. The
    // server fits the cover inside it. Default max_image_bytes (128 KiB) targets
    // 320x320 ESP32 displays, so raise it to 1 MiB for high-DPI tablet screens.
    sendspin::ArtworkRoleConfig artwork_config;
    auto side = static_cast<uint16_t>(std::clamp(static_cast<int>(artwork_size), 256, 2048));
    artwork_config.preferred_formats = {
        {.source = sendspin::SendspinImageSource::ALBUM,
         .format = sendspin::SendspinImageFormat::JPEG,
         .width = side,
         .height = side,
         .max_image_bytes = 1024U * 1024U}};
    auto& artwork = bridge->client->add_artwork(std::move(artwork_config));

    bridge->player->set_listener(bridge.get());
    bridge->player->set_output_delay_adjustable(true);
    bridge->controller->set_listener(bridge.get());
    bridge->metadata->set_listener(bridge.get());
    artwork.set_listener(bridge.get());
    bridge->client->set_listener(bridge.get());
    bridge->client->set_network_provider(bridge.get());
    bridge->client->set_persistence_provider(&bridge->persistence);
    bridge->client->set_unpaired_access_enabled(unpaired_access_enabled == JNI_TRUE);

    return reinterpret_cast<jlong>(bridge.release());
}

extern "C" JNIEXPORT jboolean JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeStart(JNIEnv* /*env*/,
                                                                 jobject /*thiz*/,
                                                                 jlong handle) {
    Bridge* bridge = bridge_from(handle);
    if (bridge == nullptr || bridge->running.load()) return JNI_FALSE;
    if (!bridge->client->start()) {
        __android_log_write(ANDROID_LOG_ERROR, TAG, "SendspinClient::start failed");
        return JNI_FALSE;
    }
    bridge->persistence.take_dirty();
    bridge->client_id = bridge->client->client_id();
    if (auto tok = bridge->client->client_pairing_token()) {
        bridge->pairing_token.assign(tok->data(), tok->size());
    }
    bridge->running.store(true, std::memory_order_release);
    bridge->loop_thread = std::thread([bridge] { bridge->run_loop(); });
    return JNI_TRUE;
}

extern "C" JNIEXPORT jstring JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeGetClientId(JNIEnv* env,
                                                                       jobject /*thiz*/,
                                                                       jlong handle) {
    Bridge* bridge = bridge_from(handle);
    if (bridge == nullptr) return env->NewStringUTF("");
    return env->NewStringUTF(bridge->client_id.c_str());
}

extern "C" JNIEXPORT jstring JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeGetPairingToken(JNIEnv* env,
                                                                           jobject /*thiz*/,
                                                                           jlong handle) {
    Bridge* bridge = bridge_from(handle);
    if (bridge == nullptr) return env->NewStringUTF("");
    return env->NewStringUTF(bridge->pairing_token.c_str());
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeSetUnpairedAccessEnabled(
    JNIEnv* /*env*/, jobject /*thiz*/, jlong handle, jboolean enabled) {
    Bridge* bridge = bridge_from(handle);
    if (bridge == nullptr || bridge->client == nullptr) return;
    bridge->client->set_unpaired_access_enabled(enabled == JNI_TRUE);
}

extern "C" JNIEXPORT jboolean JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeIsPaired(JNIEnv* /*env*/,
                                                                    jobject /*thiz*/,
                                                                    jlong handle) {
    Bridge* bridge = bridge_from(handle);
    return bridge != nullptr && bridge->paired.load(std::memory_order_relaxed) ? JNI_TRUE
                                                                               : JNI_FALSE;
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeConnect(JNIEnv* env,
                                                                   jobject /*thiz*/,
                                                                   jlong handle, jstring url) {
    Bridge* bridge = bridge_from(handle);
    if (bridge == nullptr) return;
    bridge->client->connect_to(jstring_to_string(env, url));
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeDisconnect(JNIEnv* /*env*/,
                                                                      jobject /*thiz*/,
                                                                      jlong handle,
                                                                      jint reason) {
    Bridge* bridge = bridge_from(handle);
    if (bridge == nullptr) return;
    bridge->client->disconnect(static_cast<sendspin::SendspinGoodbyeReason>(reason));
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeDestroy(JNIEnv* env,
                                                                   jobject /*thiz*/,
                                                                   jlong handle) {
    Bridge* bridge = bridge_from(handle);
    if (bridge == nullptr) return;
    if (bridge->running.exchange(false, std::memory_order_acq_rel)) {
        bridge->queue_cv.notify_all();
        if (bridge->loop_thread.joinable()) {
            bridge->loop_thread.join();
        }
    }
    bridge->client->stop();
    if (bridge->callbacks != nullptr) {
        env->DeleteGlobalRef(bridge->callbacks);
    }
    if (bridge->pcm_buffer_ref != nullptr) {
        env->DeleteGlobalRef(bridge->pcm_buffer_ref);
    }
    delete bridge;
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeNotifyAudioPlayed(
    JNIEnv* /*env*/, jobject /*thiz*/, jlong handle, jint frames, jlong timestamp_us) {
    Bridge* bridge = bridge_from(handle);
    if (bridge == nullptr || bridge->player == nullptr) return;
    bridge->player->notify_audio_played(static_cast<uint32_t>(frames), timestamp_us);
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeUpdateVolume(JNIEnv* /*env*/,
                                                                        jobject /*thiz*/,
                                                                        jlong handle,
                                                                        jint volume) {
    Bridge* bridge = bridge_from(handle);
    if (bridge == nullptr) return;
    auto value = static_cast<uint8_t>(std::clamp(static_cast<int>(volume), 0, 100));
    bridge->post([bridge, value] { bridge->player->update_volume(value); });
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeUpdateMuted(JNIEnv* /*env*/,
                                                                       jobject /*thiz*/,
                                                                       jlong handle,
                                                                       jboolean muted) {
    Bridge* bridge = bridge_from(handle);
    if (bridge == nullptr) return;
    bool value = muted == JNI_TRUE;
    bridge->post([bridge, value] { bridge->player->update_muted(value); });
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeUpdateStaticDelay(JNIEnv* /*env*/,
                                                                             jobject /*thiz*/,
                                                                             jlong handle,
                                                                             jint delay_ms) {
    Bridge* bridge = bridge_from(handle);
    if (bridge == nullptr) return;
    auto value = static_cast<uint16_t>(std::clamp(static_cast<int>(delay_ms), 0, 5000));
    bridge->post([bridge, value] { bridge->player->update_output_delay(value); });
}

extern "C" JNIEXPORT jboolean JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeSendCommand(JNIEnv* env,
                                                                       jobject /*thiz*/,
                                                                       jlong handle,
                                                                       jstring command,
                                                                       jlong arg) {
    Bridge* bridge = bridge_from(handle);
    if (bridge == nullptr || bridge->controller == nullptr) return JNI_FALSE;
    std::string name = jstring_to_string(env, command);
    auto cmd = command_value(name.c_str());
    if (!cmd) return JNI_FALSE;
    sendspin::ClientCommandControllerObject obj;
    obj.command = *cmd;
    switch (*cmd) {
        case sendspin::SendspinControllerCommand::VOLUME:
            obj.volume = static_cast<uint8_t>(std::clamp<jlong>(arg, 0, 100));
            break;
        case sendspin::SendspinControllerCommand::MUTE:
            obj.muted = arg != 0;
            break;
        case sendspin::SendspinControllerCommand::SEEK:
            obj.position_ms = static_cast<uint32_t>(std::max<jlong>(arg, 0));
            break;
        case sendspin::SendspinControllerCommand::SEEK_RELATIVE:
            obj.offset_ms = static_cast<int32_t>(arg);
            break;
        default:
            break;
    }
    return bridge->controller->send_command(obj) ? JNI_TRUE : JNI_FALSE;
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeSetNetworkReady(JNIEnv* /*env*/,
                                                                           jobject /*thiz*/,
                                                                           jlong handle,
                                                                           jboolean ready) {
    Bridge* bridge = bridge_from(handle);
    if (bridge == nullptr) return;
    bridge->network_ready.store(ready == JNI_TRUE, std::memory_order_relaxed);
}

extern "C" JNIEXPORT jboolean JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeIsConnected(JNIEnv* /*env*/,
                                                                       jobject /*thiz*/,
                                                                       jlong handle) {
    Bridge* bridge = bridge_from(handle);
    return bridge != nullptr && bridge->connected.load(std::memory_order_relaxed) ? JNI_TRUE
                                                                                  : JNI_FALSE;
}

extern "C" JNIEXPORT jboolean JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeIsTimeSynced(JNIEnv* /*env*/,
                                                                        jobject /*thiz*/,
                                                                        jlong handle) {
    Bridge* bridge = bridge_from(handle);
    return bridge != nullptr && bridge->time_synced.load(std::memory_order_relaxed) ? JNI_TRUE
                                                                                    : JNI_FALSE;
}

extern "C" JNIEXPORT jint JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeGetTrackProgressMs(JNIEnv* /*env*/,
                                                                              jobject /*thiz*/,
                                                                              jlong handle) {
    Bridge* bridge = bridge_from(handle);
    return bridge != nullptr ? bridge->live_progress_ms() : 0;
}

extern "C" JNIEXPORT jint JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeGetTrackDurationMs(JNIEnv* /*env*/,
                                                                              jobject /*thiz*/,
                                                                              jlong handle) {
    Bridge* bridge = bridge_from(handle);
    return bridge != nullptr ? bridge->duration_ms.load(std::memory_order_relaxed) : 0;
}

// The shown cover's bytes when [seq] is still the shown frame, else null.
extern "C" JNIEXPORT jbyteArray JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeGetArtwork(JNIEnv* env,
                                                                      jobject /*thiz*/,
                                                                      jlong handle, jint seq) {
    Bridge* bridge = bridge_from(handle);
    if (bridge == nullptr) return nullptr;
    std::lock_guard<std::mutex> lock(bridge->art_mutex);
    if (seq != bridge->art_seq || bridge->art_frame.empty()) return nullptr;
    auto length = static_cast<jsize>(bridge->art_frame.size());
    jbyteArray out = env->NewByteArray(length);
    if (out == nullptr) {
        clear_exception(env);
        return nullptr;
    }
    env->SetByteArrayRegion(out, 0, length,
                            reinterpret_cast<const jbyte*>(bridge->art_frame.data()));
    return out;
}

extern "C" JNIEXPORT jlong JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeMonotonicTimeUs(JNIEnv* /*env*/,
                                                                           jobject /*thiz*/) {
    return sendspin::SendspinClient::now_us();
}

extern "C" JNIEXPORT void JNICALL
Java_me_jxl_kiosk_1satellite_sendspin_NativeSendspin_nativeSetLogLevel(JNIEnv* /*env*/,
                                                                       jobject /*thiz*/,
                                                                       jint level) {
    sendspin::SendspinClient::set_log_level(static_cast<sendspin::LogLevel>(level));
}
