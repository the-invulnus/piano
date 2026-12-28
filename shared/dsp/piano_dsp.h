#pragma once

#include <cstdint>
#include <vector>

namespace nocturne {

constexpr int kSourceRate = 44100;
constexpr int kMaxVoices = 96;
constexpr int kMaxClicks = 8;

struct Sample {
    std::vector<int16_t> pcm;
    int rootMidi = 0;
    float gainComp = 1.0f;
};

enum class DampMode {
    Key,
    Pedal,
    Sostenuto,
};

struct ReleaseProfile {
    float fastSeconds;
    float settleSeconds;
    float totalSeconds;
    float firstRatio;
    float secondRatio;
};

ReleaseProfile releaseProfileFor(int midi, DampMode mode);

struct MetronomeConfig {
    bool running = false;
    float bpm = 104.0f;
    int signature = 2;  // 0: 2/4, 1: 3/4, 2: 4/4, 3: 6/8
    bool subdivision = false;
    int tone = 0;       // 0: wood, 1: electronic
    bool accent = true;
    float volume = 1.0f;
};

struct MetronomeState {
    bool running = false;
    int pulseIndex = 0;
    float pulseFraction = 0.0f;
    int swingIndex = 0;
    float swingFraction = 0.0f;
};

class PianoDsp {
public:
    PianoDsp();

    void setSamples(std::vector<Sample> samples);
    void prepare(double sampleRate);
    void reset();

    void noteOn(int midi, float velocity);
    void noteOff(int midi);
    void setSustain(bool down);
    void setSostenuto(bool down);
    void setSoft(bool down);
    void panic();

    void setProfile(int profile);
    void setMasterVolume(float volume);
    void setMetronome(const MetronomeConfig& config);
    MetronomeState metronomeState() const;

    void render(float* interleaved, int frames);
    int activeVoiceCount() const;
    double sampleRate() const { return outputSampleRate_; }
    int sampleCount() const { return static_cast<int>(samples_.size()); }

private:
    struct Biquad {
        float b0 = 1.0f;
        float b1 = 0.0f;
        float b2 = 0.0f;
        float a1 = 0.0f;
        float a2 = 0.0f;
    };

    struct Voice {
        bool active = false;
        bool held = false;
        bool sostenutoLocked = false;
        bool releasing = false;
        bool cutting = false;
        int midi = 0;
        int sampleIndex = -1;
        uint64_t age = 0;
        double position = 0.0;
        double positionIncrement = 1.0;

        float attackGain = 0.0f;
        float attackStep = 0.0f;
        float peakGain = 0.0f;
        float panL = 0.70710678f;
        float panR = 0.70710678f;

        Biquad filter;
        float filtZ1 = 0.0f;
        float filtZ2 = 0.0f;

        double relElapsedSamples = 0.0;
        double relFastSamples = 0.0;
        double relSecondEndSamples = 0.0;
        double relTotalSamples = 0.0;
        float relGain = 1.0f;
        float factor1 = 1.0f;
        float factor2 = 1.0f;
        float factor3 = 1.0f;

        double cutElapsedSamples = 0.0;
        double cutTotalSamples = 0.0;
    };

    struct ClickVoice {
        bool active = false;
        int tone = 0;
        int level = 0;
        float gain = 0.0f;
        double ageSamples = 0.0;
        double maxAgeSamples = 0.0;
        double phase = 0.0;
        double bodyPhase = 0.0;
        float env = 0.0f;
        float envDecay = 1.0f;
        float bodyEnv = 0.0f;
        float bodyEnvDecay = 1.0f;
        float noiseEnv = 0.0f;
        float noiseDecay = 1.0f;
        float noiseHp = 0.0f;
        float lastNoise = 0.0f;
        float baseFreq = 1000.0f;
        uint32_t noiseState = 0x1234567u;
    };

    struct Reverb {
        static constexpr int kCombs = 8;
        static constexpr int kAllpasses = 4;

        struct Comb {
            std::vector<float> buffer;
            int index = 0;
            float store = 0.0f;
        };

        struct Allpass {
            std::vector<float> buffer;
            int index = 0;
        };

        Comb combL[kCombs];
        Comb combR[kCombs];
        Allpass apL[kAllpasses];
        Allpass apR[kAllpasses];
        std::vector<float> preDelay;
        int preDelayIndex = 0;
        int preDelayLength_ = 0;
        float feedback = 0.82f;
        float damping = 0.35f;
        double sampleRate = 48000.0;

        void prepare(double sr);
        void setTone(float roomFeedback, float damp, float preDelayMs);
        void process(const float* inL, const float* inR, float* outL, float* outR, int frames);
        void clear();
    };

    static Biquad makeLowpass(double cutoff, double q, double sr);
    static inline float softLimit(float value);

    void renderVoice(Voice& voice, float* mixL, float* mixR, int frames);
    void startRelease(Voice& voice, DampMode mode);
    void startCut(Voice& voice, double seconds);
    Voice& allocateVoice(int midi);
    void applySoftPedal(float* mixL, float* mixR, int frames);
    void applyProfile();
    void applyMetronomeShape();
    int accentLevelForPulse(int pulse) const;
    double metronomeIntervalSamples() const;
    void triggerClick(int level);
    void renderMetronome(float* left, float* right, int frames);
    void ensureBuffers(int frames);

    std::vector<Sample> samples_;
    Voice voices_[kMaxVoices];
    ClickVoice clicks_[kMaxClicks];
    Reverb reverb_;

    double outputSampleRate_ = 48000.0;
    uint64_t voiceClock_ = 0;

    bool sustainDown_ = false;
    bool softDown_ = false;
    float softCutoff_ = 20000.0f;
    float softLevel_ = 1.0f;
    Biquad softFilter_;
    float softZ1L_ = 0.0f;
    float softZ2L_ = 0.0f;
    float softZ1R_ = 0.0f;
    float softZ2R_ = 0.0f;

    int profile_ = 0;
    float masterTarget_ = 0.0f;
    float masterSmoothed_ = 0.0f;
    float wetMix_ = 0.22f;
    float wetTarget_ = 0.22f;

    MetronomeConfig metro_;
    double metroPhaseSamples_ = 0.0;
    double metroIntervalSamples_ = 0.0;
    int metroPulse_ = 0;
    bool metroStarted_ = false;
    bool metroPendingStart_ = false;
    int metroPulsesPerBar_ = 4;
    int metroSwingsPerBar_ = 4;
    int metroPulsesPerSwing_ = 1;

    std::vector<float> mixL_;
    std::vector<float> mixR_;
    std::vector<float> wetL_;
    std::vector<float> wetR_;
};

}  // namespace nocturne
