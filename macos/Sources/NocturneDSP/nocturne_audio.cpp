#include "nocturne_audio.h"
#include "piano_dsp.h"

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <mutex>
#include <string>
#include <vector>

namespace {

constexpr int kQueueCapacity = 512;

struct RootDef {
    const char *name;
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
    float y = 1.0f;
};

class CommandQueue {
public:
    bool push(const Command &command) {
        const uint32_t write = writeIndex_.load(std::memory_order_relaxed);
        const uint32_t next = (write + 1u) % static_cast<uint32_t>(kQueueCapacity);
        if (next == readIndex_.load(std::memory_order_acquire)) return false;
        commands_[write] = command;
        writeIndex_.store(next, std::memory_order_release);
        return true;
    }

    bool pop(Command &out) {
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

class Engine {
public:
    Engine() = default;

    int loadDirectory(const std::string &directory, std::string &error) {
        std::vector<nocturne::Sample> samples;
        samples.reserve(sizeof(kRoots) / sizeof(kRoots[0]));
        for (const RootDef &root : kRoots) {
            const std::string path = directory + "/" + root.name + ".pcm";
            std::ifstream input(path, std::ios::binary | std::ios::ate);
            if (!input) {
                error = "缺少音源文件: " + path;
                return 0;
            }
            const std::streamoff bytes = input.tellg();
            if (bytes <= 0 || (bytes % 2) != 0) {
                error = "音源文件损坏: " + path;
                return 0;
            }
            input.seekg(0, std::ios::beg);
            nocturne::Sample sample;
            sample.rootMidi = root.midi;
            sample.pcm.resize(static_cast<size_t>(bytes) / sizeof(int16_t));
            input.read(reinterpret_cast<char *>(sample.pcm.data()), bytes);
            if (!input) {
                error = "音源读取中断: " + path;
                return 0;
            }

            const size_t start = std::min<size_t>(
                sample.pcm.size(),
                static_cast<size_t>(0.015 * nocturne::kSourceRate));
            const size_t end = std::min<size_t>(
                sample.pcm.size(),
                static_cast<size_t>(0.235 * nocturne::kSourceRate));
            double energy = 0.0;
            for (size_t i = start; i < end; ++i) {
                const double value = static_cast<double>(sample.pcm[i]) / 32768.0;
                energy += value * value;
            }
            const double rms =
                std::sqrt(energy / static_cast<double>(std::max<size_t>(1, end - start)));
            sample.gainComp =
                static_cast<float>(std::clamp(0.085 / std::max(rms, 1e-5), 0.55, 2.8));
            samples.push_back(std::move(sample));
        }
        dsp_.setSamples(std::move(samples));
        return static_cast<int>(dsp_.sampleCount());
    }

    void enqueue(const Command &command) {
        std::lock_guard<std::mutex> lock(producerMutex_);
        queue_.push(command);
    }

    void render(float *interleaved, int frames) {
        if (!interleaved || frames <= 0) return;
        Command command;
        while (queue_.pop(command)) {
            applyCommand(command);
        }
        dsp_.render(interleaved, frames);
        publishMetronomeState();
    }

    void renderPlanar(float *left, float *right, int frames) {
        if (!left || !right || frames <= 0) return;
        const size_t needed = static_cast<size_t>(frames) * 2u;
        if (planarScratch_.size() < needed) planarScratch_.resize(needed);
        render(planarScratch_.data(), frames);
        for (int i = 0; i < frames; ++i) {
            left[i] = planarScratch_[static_cast<size_t>(i) * 2u];
            right[i] = planarScratch_[static_cast<size_t>(i) * 2u + 1u];
        }
    }

    void prepare(double sampleRate) {
        planarScratch_.reserve(16'384);
        dsp_.prepare(sampleRate > 0.0 ? sampleRate : 48000.0);
    }

    int sampleCount() const { return dsp_.sampleCount(); }

    void getMetronomeState(float out[5]) const {
        out[0] = metroRunning_.load(std::memory_order_relaxed);
        out[1] = metroPulseIndex_.load(std::memory_order_relaxed);
        out[2] = metroPulseFraction_.load(std::memory_order_relaxed);
        out[3] = metroSwingIndex_.load(std::memory_order_relaxed);
        out[4] = metroSwingFraction_.load(std::memory_order_relaxed);
    }

private:
    void applyCommand(const Command &command) {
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
    std::vector<float> planarScratch_;
    std::atomic<float> metroRunning_{0.0f};
    std::atomic<float> metroPulseIndex_{0.0f};
    std::atomic<float> metroPulseFraction_{0.0f};
    std::atomic<float> metroSwingIndex_{0.0f};
    std::atomic<float> metroSwingFraction_{0.0f};
};

}  // namespace

struct NPEngine {
    Engine engine;
};

extern "C" {

NPEngine *np_create(void) {
    return new NPEngine();
}

void np_destroy(NPEngine *engine) {
    delete engine;
}

int np_load_directory(NPEngine *engine, const char *directory, char *error, size_t error_capacity) {
    if (!engine || !directory) return 0;
    std::string message;
    const int count = engine->engine.loadDirectory(directory, message);
    if (count == 0 && error && error_capacity > 0) {
        std::strncpy(error, message.c_str(), error_capacity - 1);
        error[error_capacity - 1] = '\0';
    }
    return count;
}

int np_sample_count(const NPEngine *engine) {
    return engine ? engine->engine.sampleCount() : 0;
}

void np_prepare(NPEngine *engine, double sample_rate) {
    if (engine) engine->engine.prepare(sample_rate);
}

void np_render(NPEngine *engine, float *interleaved_stereo, int frames) {
    if (engine) engine->engine.render(interleaved_stereo, frames);
}

void np_render_planar(NPEngine *engine, float *left, float *right, int frames) {
    if (engine) engine->engine.renderPlanar(left, right, frames);
}

void np_note_on(NPEngine *engine, int midi, float velocity) {
    if (!engine) return;
    Command command;
    command.type = kCmdNoteOn;
    command.a = midi;
    command.x = velocity;
    engine->engine.enqueue(command);
}

void np_note_off(NPEngine *engine, int midi) {
    if (!engine) return;
    Command command;
    command.type = kCmdNoteOff;
    command.a = midi;
    engine->engine.enqueue(command);
}

void np_set_sustain(NPEngine *engine, int down) {
    if (!engine) return;
    Command command;
    command.type = kCmdSustain;
    command.a = down != 0 ? 1 : 0;
    engine->engine.enqueue(command);
}

void np_set_sostenuto(NPEngine *engine, int down) {
    if (!engine) return;
    Command command;
    command.type = kCmdSostenuto;
    command.a = down != 0 ? 1 : 0;
    engine->engine.enqueue(command);
}

void np_set_soft(NPEngine *engine, int down) {
    if (!engine) return;
    Command command;
    command.type = kCmdSoft;
    command.a = down != 0 ? 1 : 0;
    engine->engine.enqueue(command);
}

void np_panic(NPEngine *engine) {
    if (!engine) return;
    Command command;
    command.type = kCmdPanic;
    engine->engine.enqueue(command);
}

void np_set_profile(NPEngine *engine, int profile) {
    if (!engine) return;
    Command command;
    command.type = kCmdSetProfile;
    command.a = profile;
    engine->engine.enqueue(command);
}

void np_set_volume(NPEngine *engine, float volume) {
    if (!engine) return;
    Command command;
    command.type = kCmdSetVolume;
    command.x = volume;
    engine->engine.enqueue(command);
}

void np_set_metronome(
    NPEngine *engine,
    int running,
    float bpm,
    int signature,
    int subdivision,
    int tone,
    int accent,
    float volume) {
    if (!engine) return;
    Command command;
    command.type = kCmdSetMetronome;
    command.a = running != 0 ? 1 : 0;
    command.b = signature;
    command.c = subdivision != 0 ? 1 : 0;
    command.d = tone;
    command.e = accent != 0 ? 1 : 0;
    command.x = bpm;
    command.y = volume;
    engine->engine.enqueue(command);
}

void np_get_metronome_state(const NPEngine *engine, float out[5]) {
    if (!engine || !out) return;
    engine->engine.getMetronomeState(out);
}

}  // extern "C"
