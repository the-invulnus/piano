#include <android/asset_manager.h>
#include <android/asset_manager_jni.h>
#include <android/log.h>
#include <jni.h>
#include <oboe/Oboe.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <memory>
#include <mutex>
#include <sstream>
#include <string>
#include <vector>

#include "piano_dsp.h"

namespace {

constexpr const char* kLogTag = "NocturneAudio";
constexpr int kQueueCapacity = 512;

struct RootDef {
    const char* name;
    int midi;
};

constexpr RootDef kRoots[] = {
    {"A0", 21},  {"C1", 24},  {"Ds1", 27}, {"Fs1", 30}, {"A1", 33},
    {"C2", 36},  {"Ds2", 39}, {"Fs2", 42}, {"A2", 45},  {"C3", 48},
    {"Ds3", 51}, {"Fs3", 54}, {"A3", 57},  {"C4", 60},  {"Ds4", 63},
    {"Fs4", 66}, {"A4", 69},  {"C5", 72},  {"Ds5", 75}, {"Fs5", 78},
    {"A5", 81},  {"C6", 84},  {"Ds6", 87}, {"Fs6", 90}, {"A6", 93},
    {"C7", 96},  {"Ds7", 99}, {"Fs7", 102}, {"A7", 105}, {"C8", 108},
};

enum CommandType : int {
    kCmdNoteOn = 1,
    kCmdNoteOff = 2,
    kCmdSustain = 3,
    kCmdSostenuto = 4,
    kCmdSoft = 5,
    kCmdPanic = 6,
    kCmdSetProfile = 7,
    kCmdSetVolume = 8,
    kCmdSetMetronome = 9,
};

struct Command {
    int type = 0;
    int a = 0;
    int b = 0;
    int c = 0;
    int d = 0;
    int e = 0;
    float x = 0.0f;
    float y = 0.0f;
};

class CommandQueue {
public:
    bool push(const Command& command) {
        const uint32_t write = writeIndex_.load(std::memory_order_relaxed);
        const uint32_t next = (write + 1u) % static_cast<uint32_t>(kQueueCapacity);
        if (next == readIndex_.load(std::memory_order_acquire)) return false;
        commands_[write] = command;
        writeIndex_.store(next, std::memory_order_release);
        return true;
    }

    bool pop(Command& out) {
        const uint32_t read = readIndex_.load(std::memory_order_relaxed);
        if (read == writeIndex_.load(std::memory_order_acquire)) return false;
        out = commands_[read];
        readIndex_.store((read + 1u) % static_cast<uint32_t>(kQueueCapacity),
                         std::memory_order_release);
        return true;
    }

private:
    Command commands_[kQueueCapacity];
    std::atomic<uint32_t> writeIndex_{0};
    std::atomic<uint32_t> readIndex_{0};
};

class PianoEngine : public oboe::AudioStreamDataCallback,
                    public oboe::AudioStreamErrorCallback {
public:
    PianoEngine() = default;
    ~PianoEngine() override { shutdown(); }

    PianoEngine(const PianoEngine&) = delete;
    PianoEngine& operator=(const PianoEngine&) = delete;

    void loadAssets(AAssetManager* assetManager) {
        if (!assetManager) {
            loadError_ = "AssetManager 不可用";
            return;
        }
        std::vector<nocturne::Sample> samples;
        samples.reserve(sizeof(kRoots) / sizeof(kRoots[0]));
        for (const RootDef& root : kRoots) {
            const std::string path = std::string("piano/") + root.name + ".pcm";
            AAsset* asset = AAssetManager_open(assetManager, path.c_str(), AASSET_MODE_BUFFER);
            if (!asset) {
                loadError_ = "缺少音源文件: " + path;
                return;
            }
            const off_t length = AAsset_getLength(asset);
            if (length <= 0 || (length % 2) != 0) {
                AAsset_close(asset);
                loadError_ = "音源文件损坏: " + path;
                return;
            }
            nocturne::Sample sample;
            sample.rootMidi = root.midi;
            sample.pcm.resize(static_cast<size_t>(length) / sizeof(int16_t));
            int64_t offset = 0;
            while (offset < static_cast<int64_t>(length)) {
                const int read = AAsset_read(
                    asset,
                    reinterpret_cast<uint8_t*>(sample.pcm.data()) + offset,
                    static_cast<size_t>(length - offset));
                if (read <= 0) break;
                offset += read;
            }
            AAsset_close(asset);
            if (offset != static_cast<int64_t>(length)) {
                loadError_ = "音源读取中断: " + path;
                return;
            }

            const size_t start =
                std::min<size_t>(sample.pcm.size(),
                                 static_cast<size_t>(0.015 * nocturne::kSourceRate));
            const size_t end =
                std::min<size_t>(sample.pcm.size(),
                                 static_cast<size_t>(0.235 * nocturne::kSourceRate));
            double energy = 0.0;
            for (size_t i = start; i < end; ++i) {
                const double value = static_cast<double>(sample.pcm[i]) / 32768.0;
                energy += value * value;
            }
            const double rms = std::sqrt(energy / static_cast<double>(std::max<size_t>(1, end - start)));
            sample.gainComp =
                static_cast<float>(std::clamp(0.085 / std::max(rms, 1e-5), 0.55, 2.8));
            samples.push_back(std::move(sample));
        }
        dsp_.setSamples(std::move(samples));
        loaded_ = true;
    }

    bool isLoaded() const { return loaded_; }
    const std::string& loadError() const { return loadError_; }

    std::string start() {
        if (!loaded_) return loadError_.empty() ? "音源尚未加载" : loadError_;
        std::lock_guard<std::mutex> lock(streamMutex_);
        wantRunning_ = true;
        shuttingDown_ = false;
        if (stream_) {
            const oboe::Result result = stream_->requestStart();
            if (result == oboe::Result::OK) {
                running_ = true;
                return {};
            }
            stream_.reset();
        }
        std::string error;
        if (!openStreamLocked(error)) {
            wantRunning_ = false;
            return error;
        }
        return {};
    }

    void stop() {
        std::lock_guard<std::mutex> lock(streamMutex_);
        wantRunning_ = false;
        running_ = false;
        if (stream_) {
            stream_->requestStop();
        }
    }

    void shutdown() {
        std::shared_ptr<oboe::AudioStream> stream;
        {
            std::lock_guard<std::mutex> lock(streamMutex_);
            shuttingDown_ = true;
            wantRunning_ = false;
            running_ = false;
            stream = std::move(stream_);
            stream_.reset();
        }
        if (stream) {
            stream->requestStop();
            stream->close();
        }
        loaded_ = false;
    }

    void enqueue(const Command& command) {
        std::lock_guard<std::mutex> lock(producerMutex_);
        if (!queue_.push(command)) {
            __android_log_print(ANDROID_LOG_WARN, kLogTag, "Command queue full; dropping %d",
                                command.type);
        }
    }

    void getMetronomeState(float* out) const {
        out[0] = metroRunning_.load(std::memory_order_relaxed);
        out[1] = metroPulseIndex_.load(std::memory_order_relaxed);
        out[2] = metroPulseFraction_.load(std::memory_order_relaxed);
        out[3] = metroSwingIndex_.load(std::memory_order_relaxed);
        out[4] = metroSwingFraction_.load(std::memory_order_relaxed);
    }

    std::string diagnostics() {
        std::lock_guard<std::mutex> lock(streamMutex_);
        std::ostringstream out;
        out << "{";
        out << "\"loaded\":" << (loaded_ ? "true" : "false");
        out << ",\"samples\":" << dsp_.sampleCount();
        out << ",\"sampleRate\":" << sampleRate_;
        out << ",\"framesPerBurst\":" << framesPerBurst_;
        out << ",\"bufferFrames\":" << bufferSize_;
        out << ",\"running\":" << (running_.load() ? "true" : "false");
        out << ",\"streamMode\":\"" << streamMode_ << "\"";
        int xRuns = -1;
        if (stream_) {
            const oboe::ResultWithValue<int32_t> count = stream_->getXRunCount();
            if (count) xRuns = count.value();
            framesPerBurst_ = stream_->getFramesPerBurst();
            bufferSize_ = stream_->getBufferSizeInFrames();
            sampleRate_ = stream_->getSampleRate();
        }
        out << ",\"xRuns\":" << xRuns;
        if (!loaded_ && !loadError_.empty()) {
            out << ",\"error\":\"" << loadError_ << "\"";
        } else if (!lastError_.empty()) {
            out << ",\"error\":\"" << lastError_ << "\"";
        }
        out << "}";
        return out.str();
    }

    oboe::DataCallbackResult onAudioReady(
        oboe::AudioStream* audioStream,
        void* audioData,
        int32_t numFrames) override {
        (void)audioStream;
        Command command;
        while (queue_.pop(command)) {
            applyCommand(command);
        }
        dsp_.render(static_cast<float*>(audioData), numFrames);
        publishMetronomeState();
        return oboe::DataCallbackResult::Continue;
    }

    void onErrorAfterClose(oboe::AudioStream* audioStream, oboe::Result error) override {
        __android_log_print(ANDROID_LOG_WARN, kLogTag, "Stream error after close: %s",
                            oboe::convertToText(error));
        std::shared_ptr<oboe::AudioStream> closedStream;
        bool shouldReopen = false;
        {
            std::lock_guard<std::mutex> lock(streamMutex_);
            running_ = false;
            if (stream_.get() == audioStream) {
                closedStream = std::move(stream_);
                stream_.reset();
            }
            shouldReopen = wantRunning_ && !shuttingDown_;
        }
        if (closedStream) {
            closedStream->close();
        }
        if (shouldReopen) {
            std::lock_guard<std::mutex> lock(streamMutex_);
            if (!stream_ && wantRunning_ && !shuttingDown_) {
                std::string errorText;
                if (!openStreamLocked(errorText)) {
                    __android_log_print(ANDROID_LOG_ERROR, kLogTag, "Reopen failed: %s",
                                        errorText.c_str());
                }
            }
        }
    }

private:
    bool openStreamLocked(std::string& error) {
        struct Attempt {
            oboe::SharingMode sharing;
            oboe::PerformanceMode performance;
            const char* label;
        };
        const Attempt attempts[] = {
            {oboe::SharingMode::Exclusive, oboe::PerformanceMode::LowLatency,
             "AAudio Exclusive LowLatency"},
            {oboe::SharingMode::Shared, oboe::PerformanceMode::LowLatency,
             "Shared LowLatency"},
            {oboe::SharingMode::Shared, oboe::PerformanceMode::None, "Shared"},
        };
        std::string attemptErrors;
        for (const Attempt& attempt : attempts) {
            oboe::AudioStreamBuilder builder;
            builder.setDirection(oboe::Direction::Output)
                ->setPerformanceMode(attempt.performance)
                ->setSharingMode(attempt.sharing)
                ->setFormat(oboe::AudioFormat::Float)
                ->setChannelCount(oboe::ChannelCount::Stereo)
                ->setUsage(oboe::Usage::Media)
                ->setContentType(oboe::ContentType::Music)
                ->setChannelConversionAllowed(true)
                ->setFormatConversionAllowed(true)
                ->setDataCallback(this)
                ->setErrorCallback(this);
            std::shared_ptr<oboe::AudioStream> stream;
            const oboe::Result openResult = builder.openStream(stream);
            if (openResult != oboe::Result::OK || !stream) {
                attemptErrors += attempt.label;
                attemptErrors += ": ";
                attemptErrors += oboe::convertToText(openResult);
                attemptErrors += "; ";
                continue;
            }
            const int32_t sampleRate = stream->getSampleRate();
            dsp_.prepare(sampleRate > 0 ? sampleRate : 48000);
            const oboe::Result startResult = stream->requestStart();
            if (startResult != oboe::Result::OK) {
                stream->close();
                attemptErrors += attempt.label;
                attemptErrors += " start: ";
                attemptErrors += oboe::convertToText(startResult);
                attemptErrors += "; ";
                continue;
            }
            stream_ = std::move(stream);
            sampleRate_ = stream_->getSampleRate();
            framesPerBurst_ = stream_->getFramesPerBurst();
            bufferSize_ = stream_->getBufferSizeInFrames();
            streamMode_ = attempt.label;
            lastError_.clear();
            running_ = true;
            __android_log_print(
                ANDROID_LOG_INFO, kLogTag,
                "Audio stream started: %s, sr=%d, burst=%d, buffer=%d", streamMode_.c_str(),
                sampleRate_, framesPerBurst_, bufferSize_);
            error.clear();
            return true;
        }
        lastError_ = attemptErrors.empty() ? "无法打开音频输出" : attemptErrors;
        error = lastError_;
        __android_log_print(ANDROID_LOG_ERROR, kLogTag, "Failed to open stream: %s",
                            lastError_.c_str());
        return false;
    }

    void applyCommand(const Command& command) {
        switch (command.type) {
            case kCmdNoteOn:
                dsp_.noteOn(command.a, command.x);
                break;
            case kCmdNoteOff:
                dsp_.noteOff(command.a);
                break;
            case kCmdSustain:
                dsp_.setSustain(command.a != 0);
                break;
            case kCmdSostenuto:
                dsp_.setSostenuto(command.a != 0);
                break;
            case kCmdSoft:
                dsp_.setSoft(command.a != 0);
                break;
            case kCmdPanic:
                dsp_.panic();
                dsp_.setSoft(false);
                break;
            case kCmdSetProfile:
                dsp_.setProfile(command.a);
                break;
            case kCmdSetVolume:
                dsp_.setMasterVolume(command.x);
                break;
            case kCmdSetMetronome: {
                nocturne::MetronomeConfig config;
                config.running = command.a != 0;
                config.bpm = command.x;
                config.signature = command.b;
                config.subdivision = command.c != 0;
                config.tone = command.d;
                config.accent = command.e != 0;
                config.volume = command.y;
                dsp_.setMetronome(config);
                break;
            }
            default:
                break;
        }
    }

    void publishMetronomeState() {
        const nocturne::MetronomeState state = dsp_.metronomeState();
        metroRunning_.store(state.running ? 1.0f : 0.0f, std::memory_order_relaxed);
        metroPulseIndex_.store(static_cast<float>(state.pulseIndex), std::memory_order_relaxed);
        metroPulseFraction_.store(state.pulseFraction, std::memory_order_relaxed);
        metroSwingIndex_.store(static_cast<float>(state.swingIndex), std::memory_order_relaxed);
        metroSwingFraction_.store(state.swingFraction, std::memory_order_relaxed);
    }

    nocturne::PianoDsp dsp_;
    CommandQueue queue_;
    std::mutex producerMutex_;
    std::mutex streamMutex_;
    std::shared_ptr<oboe::AudioStream> stream_;
    bool loaded_ = false;
    bool wantRunning_ = false;
    bool shuttingDown_ = false;
    std::atomic<bool> running_{false};
    std::string loadError_;
    std::string lastError_;
    std::string streamMode_ = "not started";
    int sampleRate_ = 0;
    int framesPerBurst_ = 0;
    int bufferSize_ = 0;

    std::atomic<float> metroRunning_{0.0f};
    std::atomic<float> metroPulseIndex_{0.0f};
    std::atomic<float> metroPulseFraction_{0.0f};
    std::atomic<float> metroSwingIndex_{0.0f};
    std::atomic<float> metroSwingFraction_{0.0f};
};

inline PianoEngine* engineFrom(jlong handle) {
    return reinterpret_cast<PianoEngine*>(handle);
}

inline void push(jlong handle, Command command) {
    PianoEngine* engine = engineFrom(handle);
    if (engine) engine->enqueue(command);
}

}  // namespace

extern "C" {

JNIEXPORT jlong JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativeCreate(JNIEnv* env, jobject, jobject assetManager) {
    auto* engine = new PianoEngine();
    AAssetManager* manager = AAssetManager_fromJava(env, assetManager);
    engine->loadAssets(manager);
    return reinterpret_cast<jlong>(engine);
}

JNIEXPORT jstring JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativeStart(JNIEnv* env, jobject, jlong handle) {
    PianoEngine* engine = engineFrom(handle);
    if (!engine) return env->NewStringUTF("音频引擎未初始化");
    const std::string error = engine->start();
    if (error.empty()) return nullptr;
    return env->NewStringUTF(error.c_str());
}

JNIEXPORT void JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativeStop(JNIEnv*, jobject, jlong handle) {
    PianoEngine* engine = engineFrom(handle);
    if (engine) engine->stop();
}

JNIEXPORT void JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativeDestroy(JNIEnv*, jobject, jlong handle) {
    PianoEngine* engine = engineFrom(handle);
    if (!engine) return;
    engine->shutdown();
    delete engine;
}

JNIEXPORT void JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativeNoteOn(
    JNIEnv*, jobject, jlong handle, jint midi, jfloat velocity) {
    Command command;
    command.type = kCmdNoteOn;
    command.a = static_cast<int>(midi);
    command.x = static_cast<float>(velocity);
    push(handle, command);
}

JNIEXPORT void JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativeNoteOff(JNIEnv*, jobject, jlong handle, jint midi) {
    Command command;
    command.type = kCmdNoteOff;
    command.a = static_cast<int>(midi);
    push(handle, command);
}

JNIEXPORT void JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativeSetSustain(JNIEnv*, jobject, jlong handle, jboolean down) {
    Command command;
    command.type = kCmdSustain;
    command.a = down ? 1 : 0;
    push(handle, command);
}

JNIEXPORT void JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativeSetSostenuto(JNIEnv*, jobject, jlong handle, jboolean down) {
    Command command;
    command.type = kCmdSostenuto;
    command.a = down ? 1 : 0;
    push(handle, command);
}

JNIEXPORT void JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativeSetSoft(JNIEnv*, jobject, jlong handle, jboolean down) {
    Command command;
    command.type = kCmdSoft;
    command.a = down ? 1 : 0;
    push(handle, command);
}

JNIEXPORT void JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativePanic(JNIEnv*, jobject, jlong handle) {
    Command command;
    command.type = kCmdPanic;
    push(handle, command);
}

JNIEXPORT void JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativeSetProfile(JNIEnv*, jobject, jlong handle, jint profile) {
    Command command;
    command.type = kCmdSetProfile;
    command.a = static_cast<int>(profile);
    push(handle, command);
}

JNIEXPORT void JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativeSetVolume(JNIEnv*, jobject, jlong handle, jfloat volume) {
    Command command;
    command.type = kCmdSetVolume;
    command.x = static_cast<float>(volume);
    push(handle, command);
}

JNIEXPORT void JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativeSetMetronome(
    JNIEnv*,
    jobject,
    jlong handle,
    jboolean running,
    jfloat bpm,
    jint signature,
    jboolean subdivision,
    jint tone,
    jboolean accent,
    jfloat volume) {
    Command command;
    command.type = kCmdSetMetronome;
    command.a = running ? 1 : 0;
    command.b = static_cast<int>(signature);
    command.c = subdivision ? 1 : 0;
    command.d = static_cast<int>(tone);
    command.e = accent ? 1 : 0;
    command.x = static_cast<float>(bpm);
    command.y = static_cast<float>(volume);
    push(handle, command);
}

JNIEXPORT void JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativeGetMetronomeState(
    JNIEnv* env, jobject, jlong handle, jfloatArray out) {
    PianoEngine* engine = engineFrom(handle);
    if (!engine || !out || env->GetArrayLength(out) < 5) return;
    float values[5] = {};
    engine->getMetronomeState(values);
    env->SetFloatArrayRegion(out, 0, 5, values);
}

JNIEXPORT jstring JNICALL
Java_com_nocturne_piano_audio_NativePianoEngine_nativeGetDiagnostics(JNIEnv* env, jobject, jlong handle) {
    PianoEngine* engine = engineFrom(handle);
    if (!engine) return env->NewStringUTF("{}");
    return env->NewStringUTF(engine->diagnostics().c_str());
}

}  // extern "C"
