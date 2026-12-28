#include "piano_dsp.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace nocturne {

namespace {

constexpr float kPi = 3.14159265358979323846f;
constexpr float kTwoPi = 6.28318530717958647692f;
constexpr double kSourceRateD = 44100.0;

constexpr float kMasterTrim = 2.4f;
constexpr float kMasterVolumeExponent = 1.35f;
constexpr float kHardClipCeiling = 0.82f;

struct Region {
    int maxMidi;
    ReleaseProfile profile;
};

constexpr Region kRegions[] = {
    {35, {0.085f, 0.260f, 1.680f, 0.340f, 0.090f}},
    {47, {0.078f, 0.240f, 1.540f, 0.320f, 0.085f}},
    {59, {0.070f, 0.220f, 1.400f, 0.300f, 0.080f}},
    {71, {0.062f, 0.190f, 1.200f, 0.280f, 0.075f}},
    {83, {0.055f, 0.165f, 1.050f, 0.250f, 0.068f}},
    {89, {0.048f, 0.130f, 0.800f, 0.220f, 0.058f}},
    {127, {0.060f, 0.340f, 2.000f, 0.880f, 0.780f}},
};

constexpr int kCombTuningL[8] = {1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617};
constexpr int kCombTuningR[8] = {1139, 1211, 1300, 1379, 1445, 1514, 1580, 1640};
constexpr int kAllpassTuningL[4] = {556, 441, 341, 225};
constexpr int kAllpassTuningR[4] = {579, 464, 364, 248};
constexpr float kReverbInputGain = 0.015f;
constexpr float kReverbOutputGain = 2.6f;

struct ReverbProfile {
    float wet;
    float feedback;
    float damping;
    float preDelayMs;
};

constexpr ReverbProfile kReverbProfiles[3] = {
    {0.22f, 0.810f, 0.420f, 14.0f},
    {0.44f, 0.915f, 0.270f, 26.0f},
    {0.10f, 0.740f, 0.460f, 9.0f},
};

constexpr float kLevelScale[3] = {0.40f, 0.54f, 0.72f};
constexpr float kWoodFreq[3] = {860.0f, 1030.0f, 1260.0f};
constexpr float kElectronicFreq[3] = {990.0f, 1320.0f, 1760.0f};
constexpr float kClickMaster = 0.22f;

inline float clampf(float value, float low, float high) {
    return value < low ? low : (value > high ? high : value);
}

inline double clampd(double value, double low, double high) {
    return value < low ? low : (value > high ? high : value);
}

inline float nextNoise(uint32_t& state) {
    state ^= state << 13;
    state ^= state >> 17;
    state ^= state << 5;
    return static_cast<float>(static_cast<int32_t>(state)) * (1.0f / 2147483648.0f);
}

}  // namespace

ReleaseProfile releaseProfileFor(int midi, DampMode mode) {
    const Region* region = &kRegions[sizeof(kRegions) / sizeof(kRegions[0]) - 1];
    for (const Region& candidate : kRegions) {
        if (midi <= candidate.maxMidi) {
            region = &candidate;
            break;
        }
    }
    float timeScale = 1.0f;
    float ratioBoost = 0.0f;
    if (mode == DampMode::Pedal) {
        timeScale = 1.12f;
        ratioBoost = 0.05f;
    } else if (mode == DampMode::Sostenuto) {
        timeScale = 1.06f;
        ratioBoost = 0.02f;
    }
    ReleaseProfile profile = region->profile;
    profile.fastSeconds *= timeScale;
    profile.settleSeconds *= timeScale;
    profile.totalSeconds *= timeScale;
    profile.firstRatio = std::min(0.94f, profile.firstRatio + ratioBoost);
    profile.secondRatio = std::min(0.90f, profile.secondRatio + ratioBoost * 0.4f);
    return profile;
}

// ---------------------------------------------------------------------------
// Reverb
// ---------------------------------------------------------------------------

void PianoDsp::Reverb::prepare(double sr) {
    sampleRate = sr;
    const double scale = sr / 44100.0;
    auto scaled = [scale](int base, int extra) {
        return std::max(16, static_cast<int>(std::lround((base + extra) * scale)));
    };
    for (int i = 0; i < kCombs; ++i) {
        combL[i].buffer.assign(scaled(kCombTuningL[i], 0), 0.0f);
        combL[i].index = 0;
        combL[i].store = 0.0f;
        combR[i].buffer.assign(scaled(kCombTuningR[i], 0), 0.0f);
        combR[i].index = 0;
        combR[i].store = 0.0f;
    }
    for (int i = 0; i < kAllpasses; ++i) {
        apL[i].buffer.assign(scaled(kAllpassTuningL[i], 0), 0.0f);
        apL[i].index = 0;
        apR[i].buffer.assign(scaled(kAllpassTuningR[i], 0), 0.0f);
        apR[i].index = 0;
    }
    preDelay.assign(std::max(1, static_cast<int>(std::lround(0.030 * sr))), 0.0f);
    preDelayIndex = 0;
    preDelayLength_ = static_cast<int>(preDelay.size());
}

void PianoDsp::Reverb::setTone(float roomFeedback, float damp, float preDelayMs) {
    feedback = roomFeedback;
    damping = damp;
    const int length = std::clamp(
        static_cast<int>(std::lround(preDelayMs * 0.001 * sampleRate)),
        1,
        static_cast<int>(preDelay.size()));
    if (length != preDelayLength_) {
        std::fill(preDelay.begin(), preDelay.end(), 0.0f);
        preDelayIndex = 0;
        preDelayLength_ = length;
    }
}

void PianoDsp::Reverb::clear() {
    for (auto& comb : combL) {
        std::fill(comb.buffer.begin(), comb.buffer.end(), 0.0f);
        comb.index = 0;
        comb.store = 0.0f;
    }
    for (auto& comb : combR) {
        std::fill(comb.buffer.begin(), comb.buffer.end(), 0.0f);
        comb.index = 0;
        comb.store = 0.0f;
    }
    for (auto& ap : apL) {
        std::fill(ap.buffer.begin(), ap.buffer.end(), 0.0f);
        ap.index = 0;
    }
    for (auto& ap : apR) {
        std::fill(ap.buffer.begin(), ap.buffer.end(), 0.0f);
        ap.index = 0;
    }
    std::fill(preDelay.begin(), preDelay.end(), 0.0f);
    preDelayIndex = 0;
}

void PianoDsp::Reverb::process(
    const float* inL,
    const float* inR,
    float* outL,
    float* outR,
    int frames) {
    const float damp = damping;
    const float fb = feedback;
    const int preLen = preDelayLength_;
    for (int i = 0; i < frames; ++i) {
        const float mono = (inL[i] + inR[i]) * kReverbInputGain;
        const float delayed = preDelay[preDelayIndex];
        preDelay[preDelayIndex] = mono;
        preDelayIndex += 1;
        if (preDelayIndex >= preLen) preDelayIndex = 0;
        const float input = delayed;

        float accL = 0.0f;
        float accR = 0.0f;
        for (int c = 0; c < kCombs; ++c) {
            Comb& cl = combL[c];
            const float out = cl.buffer[cl.index];
            cl.store = out * (1.0f - damp) + cl.store * damp;
            cl.buffer[cl.index] = input + cl.store * fb;
            if (++cl.index >= static_cast<int>(cl.buffer.size())) cl.index = 0;
            accL += out;

            Comb& cr = combR[c];
            const float outR = cr.buffer[cr.index];
            cr.store = outR * (1.0f - damp) + cr.store * damp;
            cr.buffer[cr.index] = input + cr.store * fb;
            if (++cr.index >= static_cast<int>(cr.buffer.size())) cr.index = 0;
            accR += outR;
        }

        for (int a = 0; a < kAllpasses; ++a) {
            Allpass& al = apL[a];
            const float bufferOut = al.buffer[al.index];
            const float output = -accL + bufferOut;
            al.buffer[al.index] = accL + bufferOut * 0.5f;
            if (++al.index >= static_cast<int>(al.buffer.size())) al.index = 0;
            accL = output;

            Allpass& ar = apR[a];
            const float bufferOutR = ar.buffer[ar.index];
            const float outputR = -accR + bufferOutR;
            ar.buffer[ar.index] = accR + bufferOutR * 0.5f;
            if (++ar.index >= static_cast<int>(ar.buffer.size())) ar.index = 0;
            accR = outputR;
        }

        outL[i] = accL * kReverbOutputGain;
        outR[i] = accR * kReverbOutputGain;
    }
}

// ---------------------------------------------------------------------------
// PianoDsp
// ---------------------------------------------------------------------------

PianoDsp::PianoDsp() {
    prepare(outputSampleRate_);
    applyProfile();
    metroIntervalSamples_ = metronomeIntervalSamples();
}

PianoDsp::Biquad PianoDsp::makeLowpass(double cutoff, double q, double sr) {
    const double safeCutoff = std::clamp(cutoff, 20.0, sr * 0.45);
    const double w0 = 2.0 * 3.14159265358979323846 * safeCutoff / sr;
    const double cosW = std::cos(w0);
    const double alpha = std::sin(w0) / (2.0 * std::max(0.05, q));
    const double a0 = 1.0 + alpha;
    Biquad bq;
    bq.b0 = static_cast<float>((1.0 - cosW) * 0.5 / a0);
    bq.b1 = static_cast<float>((1.0 - cosW) / a0);
    bq.b2 = bq.b0;
    bq.a1 = static_cast<float>(-2.0 * cosW / a0);
    bq.a2 = static_cast<float>((1.0 - alpha) / a0);
    return bq;
}

inline float PianoDsp::softLimit(float value) {
    if (!std::isfinite(value)) return 0.0f;
    const float magnitude = std::fabs(value);
    if (magnitude <= kHardClipCeiling) return value;
    const float headroom = 1.0f - kHardClipCeiling;
    const float limited =
        kHardClipCeiling + headroom * std::tanh((magnitude - kHardClipCeiling) / headroom);
    return value < 0.0f ? -limited : limited;
}

void PianoDsp::setSamples(std::vector<Sample> samples) {
    samples_ = std::move(samples);
    std::sort(
        samples_.begin(),
        samples_.end(),
        [](const Sample& a, const Sample& b) { return a.rootMidi < b.rootMidi; });
    reset();
}

void PianoDsp::prepare(double sampleRate) {
    outputSampleRate_ = std::clamp(sampleRate, 8000.0, 192000.0);
    voiceClock_ = 0;
    for (Voice& voice : voices_) voice = Voice{};
    for (ClickVoice& click : clicks_) click = ClickVoice{};
    reverb_.prepare(outputSampleRate_);
    applyProfile();
    softCutoff_ = 20000.0f;
    softLevel_ = 1.0f;
    softZ1L_ = softZ2L_ = softZ1R_ = softZ2R_ = 0.0f;
    sustainDown_ = false;
    softDown_ = false;
    masterSmoothed_ = masterTarget_;
    wetMix_ = wetTarget_;
    metroPhaseSamples_ = 0.0;
    metroPulse_ = 0;
    metroStarted_ = false;
    metroPendingStart_ = metro_.running;
    applyMetronomeShape();
    metroIntervalSamples_ = metronomeIntervalSamples();
    mixL_.reserve(4096);
    mixR_.reserve(4096);
    wetL_.reserve(4096);
    wetR_.reserve(4096);
    reverb_.clear();
}

void PianoDsp::reset() {
    for (Voice& voice : voices_) voice = Voice{};
    for (ClickVoice& click : clicks_) click = ClickVoice{};
    reverb_.clear();
    sustainDown_ = false;
    softDown_ = false;
    softCutoff_ = 20000.0f;
    softLevel_ = 1.0f;
    softZ1L_ = softZ2L_ = softZ1R_ = softZ2R_ = 0.0f;
    metroPhaseSamples_ = 0.0;
    metroPulse_ = 0;
    metroStarted_ = false;
    metroPendingStart_ = metro_.running;
}

void PianoDsp::ensureBuffers(int frames) {
    if (static_cast<int>(mixL_.size()) < frames) {
        mixL_.resize(frames);
        mixR_.resize(frames);
        wetL_.resize(frames);
        wetR_.resize(frames);
    }
}

void PianoDsp::applyProfile() {
    const int index = std::clamp(profile_, 0, 2);
    const ReverbProfile& p = kReverbProfiles[index];
    wetTarget_ = p.wet;
    reverb_.setTone(p.feedback, p.damping, p.preDelayMs);
}

void PianoDsp::setProfile(int profile) {
    const int next = std::clamp(profile, 0, 2);
    if (next == profile_) return;
    profile_ = next;
    applyProfile();
}

void PianoDsp::setMasterVolume(float volume) {
    const float v = clampf(volume, 0.0f, 1.0f);
    masterTarget_ = std::pow(v, kMasterVolumeExponent) * kMasterTrim;
    if (masterSmoothed_ <= 0.0f && v > 0.0f) {
        masterSmoothed_ = masterTarget_;
    }
}

void PianoDsp::applyMetronomeShape() {
    switch (metro_.signature) {
        case 0:
            metroPulsesPerBar_ = 2;
            metroSwingsPerBar_ = 2;
            metroPulsesPerSwing_ = 1;
            break;
        case 1:
            metroPulsesPerBar_ = 3;
            metroSwingsPerBar_ = 3;
            metroPulsesPerSwing_ = 1;
            break;
        case 3:
            metroPulsesPerBar_ = 6;
            metroSwingsPerBar_ = 2;
            metroPulsesPerSwing_ = 3;
            break;
        case 2:
        default:
            metroPulsesPerBar_ = 4;
            metroSwingsPerBar_ = 4;
            metroPulsesPerSwing_ = 1;
            break;
    }
}

double PianoDsp::metronomeIntervalSamples() const {
    const double bpm = std::clamp(static_cast<double>(metro_.bpm), 40.0, 220.0);
    double secondsPerPulse = 60.0 / bpm;
    if (metro_.signature == 3) {
        secondsPerPulse /= 3.0;
    }
    return std::max(64.0, secondsPerPulse * outputSampleRate_);
}

int PianoDsp::accentLevelForPulse(int pulse) const {
    if (!metro_.accent) return 1;
    const int perBar = std::max(1, metroPulsesPerBar_);
    const int idx = pulse % perBar;
    if (idx == 0) return 2;
    if (metro_.signature == 3) {
        return idx == 3 ? 1 : 0;
    }
    return 1;
}

void PianoDsp::setMetronome(const MetronomeConfig& config) {
    const bool wasRunning = metro_.running;
    const int oldSignature = metro_.signature;
    const double oldInterval = metroIntervalSamples_;
    const double phaseFraction =
        oldInterval > 1.0 ? clampd(metroPhaseSamples_ / oldInterval, 0.0, 0.9999) : 0.0;

    metro_ = config;
    metro_.bpm = clampf(config.bpm, 40.0f, 220.0f);
    metro_.volume = clampf(config.volume, 0.0f, 1.5f);
    applyMetronomeShape();
    metroIntervalSamples_ = metronomeIntervalSamples();

    if (!metro_.running) {
        metroPendingStart_ = false;
        metroStarted_ = false;
        metroPhaseSamples_ = 0.0;
        metroPulse_ = 0;
        return;
    }

    if (!wasRunning) {
        metroPendingStart_ = true;
        metroStarted_ = false;
        metroPhaseSamples_ = 0.0;
        metroPulse_ = 0;
        return;
    }

    if (metro_.signature != oldSignature) {
        metroPendingStart_ = true;
        metroStarted_ = false;
        metroPhaseSamples_ = 0.0;
        metroPulse_ = 0;
        return;
    }

    metroPhaseSamples_ = phaseFraction * metroIntervalSamples_;
}

MetronomeState PianoDsp::metronomeState() const {
    MetronomeState state;
    state.running = metro_.running;
    if (!metro_.running || metroIntervalSamples_ <= 1.0) return state;
    const double fraction = clampd(metroPhaseSamples_ / metroIntervalSamples_, 0.0, 0.9999);
    state.pulseFraction = static_cast<float>(fraction);
    state.pulseIndex =
        metroPulsesPerBar_ > 0 ? ((metroPulse_ % metroPulsesPerBar_) + metroPulsesPerBar_) %
                                     metroPulsesPerBar_
                               : 0;
    if (metro_.signature == 3) {
        state.swingIndex = (state.pulseIndex / 3) % 2;
        state.swingFraction =
            static_cast<float>(((state.pulseIndex % 3) + fraction) / 3.0);
    } else {
        state.swingIndex =
            metroSwingsPerBar_ > 0 ? (state.pulseIndex % metroSwingsPerBar_) : 0;
        state.swingFraction = static_cast<float>(fraction);
    }
    return state;
}

void PianoDsp::noteOn(int midi, float velocity) {
    if (samples_.empty()) return;
    const int safeMidi = std::clamp(midi, 21, 108);
    const float safeVelocity = clampf(velocity, 0.05f, 1.0f);

    // A repeated strike without an intervening note-off replaces the held string.
    for (Voice& voice : voices_) {
        if (voice.active && voice.midi == safeMidi && voice.held && !voice.cutting) {
            voice.held = false;
            voice.sostenutoLocked = false;
            startCut(voice, 0.025);
        }
    }

    int nearestIndex = 0;
    int bestDistance = 1000;
    for (int i = 0; i < static_cast<int>(samples_.size()); ++i) {
        const int distance = std::abs(samples_[static_cast<size_t>(i)].rootMidi - safeMidi);
        if (distance < bestDistance) {
            bestDistance = distance;
            nearestIndex = i;
        }
    }
    const Sample& sample = samples_[static_cast<size_t>(nearestIndex)];
    if (sample.pcm.empty()) return;

    Voice& voice = allocateVoice(safeMidi);
    voice = Voice{};
    voice.active = true;
    voice.held = true;
    voice.midi = safeMidi;
    voice.sampleIndex = nearestIndex;
    voice.age = ++voiceClock_;
    voice.position = 0.0;
    const double pitchRatio = std::pow(2.0, static_cast<double>(safeMidi - sample.rootMidi) / 12.0);
    voice.positionIncrement = pitchRatio * kSourceRateD / outputSampleRate_;

    const float pitchGain = 0.34f + 1.15f * std::pow(safeVelocity, 1.4f);
    voice.peakGain = pitchGain * sample.gainComp;
    const float pan = clampf((static_cast<float>(safeMidi) - 64.0f) / 44.0f * 0.28f, -0.24f, 0.26f);
    const float angle = (pan + 1.0f) * (kPi * 0.25f);
    voice.panL = std::cos(angle);
    voice.panR = std::sin(angle);

    const double cutoff =
        2500.0 + 15000.0 * std::pow(static_cast<double>(safeVelocity), 1.25);
    voice.filter = makeLowpass(cutoff, 0.42, outputSampleRate_);
    voice.attackGain = 0.0f;
    voice.attackStep = static_cast<float>(1.0 / std::max(1.0, 0.005 * outputSampleRate_));
}

void PianoDsp::noteOff(int midi) {
    for (Voice& voice : voices_) {
        if (!voice.active || voice.midi != midi || voice.releasing || voice.cutting) continue;
        voice.held = false;
        if (!sustainDown_ && !voice.sostenutoLocked) {
            startRelease(voice, DampMode::Key);
        }
    }
}

void PianoDsp::setSustain(bool down) {
    if (sustainDown_ == down) return;
    sustainDown_ = down;
    if (!down) {
        for (Voice& voice : voices_) {
            if (voice.active && !voice.held && !voice.sostenutoLocked && !voice.releasing &&
                !voice.cutting) {
                startRelease(voice, DampMode::Pedal);
            }
        }
    }
}

void PianoDsp::setSostenuto(bool down) {
    if (down) {
        for (Voice& voice : voices_) {
            if (voice.active && voice.held && !voice.releasing && !voice.cutting) {
                voice.sostenutoLocked = true;
            }
        }
        return;
    }
    for (Voice& voice : voices_) {
        if (!voice.active || !voice.sostenutoLocked) continue;
        voice.sostenutoLocked = false;
        if (!voice.held && !sustainDown_ && !voice.releasing && !voice.cutting) {
            startRelease(voice, DampMode::Sostenuto);
        }
    }
}

void PianoDsp::setSoft(bool down) {
    softDown_ = down;
}

void PianoDsp::panic() {
    sustainDown_ = false;
    softDown_ = false;
    for (Voice& voice : voices_) {
        if (!voice.active) continue;
        voice.held = false;
        voice.sostenutoLocked = false;
        if (!voice.cutting) startCut(voice, 0.025);
    }
}

void PianoDsp::startRelease(Voice& voice, DampMode mode) {
    if (!voice.active || voice.cutting || voice.releasing) return;
    const ReleaseProfile profile = releaseProfileFor(voice.midi, mode);
    const double sr = outputSampleRate_;
    const double fastSamples = std::max(1.0, static_cast<double>(profile.fastSeconds) * sr);
    const double settleSamples = std::max(1.0, static_cast<double>(profile.settleSeconds) * sr);
    const double totalSamples = std::max(
        fastSamples + settleSamples + 16.0,
        static_cast<double>(profile.totalSeconds) * sr);
    const double tailSamples = std::max(1.0, totalSamples - fastSamples - settleSamples);

    voice.releasing = true;
    voice.relElapsedSamples = 0.0;
    voice.relFastSamples = fastSamples;
    voice.relSecondEndSamples = fastSamples + settleSamples;
    voice.relTotalSamples = totalSamples;
    voice.relGain = 1.0f;
    voice.factor1 = std::pow(profile.firstRatio, 1.0f / static_cast<float>(fastSamples));
    voice.factor2 = std::pow(
        profile.secondRatio / profile.firstRatio,
        1.0f / static_cast<float>(settleSamples));
    voice.factor3 = std::pow(
        0.0001f / profile.secondRatio,
        1.0f / static_cast<float>(tailSamples));
}

void PianoDsp::startCut(Voice& voice, double seconds) {
    if (!voice.active) return;
    voice.releasing = false;
    voice.cutting = true;
    voice.held = false;
    voice.sostenutoLocked = false;
    voice.cutElapsedSamples = 0.0;
    voice.cutTotalSamples = std::max(8.0, seconds * outputSampleRate_);
}

PianoDsp::Voice& PianoDsp::allocateVoice(int midi) {
    (void)midi;
    for (Voice& voice : voices_) {
        if (!voice.active) return voice;
    }
    Voice* best = &voices_[0];
    float bestScore = 1.0e9f;
    for (Voice& voice : voices_) {
        float score = voice.peakGain * (voice.attackGain > 0.01f ? voice.attackGain : 0.01f) *
                      voice.relGain;
        if (voice.cutting) score *= 0.05f;
        else if (voice.releasing) score *= 0.25f;
        if (voice.held && !voice.releasing && !voice.cutting) score += 10.0f;
        if (score < bestScore) {
            bestScore = score;
            best = &voice;
        }
    }
    return *best;
}

void PianoDsp::renderVoice(Voice& voice, float* mixL, float* mixR, int frames) {
    const Sample& sample = samples_[static_cast<size_t>(voice.sampleIndex)];
    const int16_t* pcm = sample.pcm.data();
    const int sampleLength = static_cast<int>(sample.pcm.size());
    double position = voice.position;
    const double increment = voice.positionIncrement;
    float attack = voice.attackGain;
    const float attackStep = voice.attackStep;
    const float panL = voice.panL;
    const float panR = voice.panR;
    const float peak = voice.peakGain * (1.0f / 32768.0f);

    const float b0 = voice.filter.b0;
    const float b1 = voice.filter.b1;
    const float b2 = voice.filter.b2;
    const float a1 = voice.filter.a1;
    const float a2 = voice.filter.a2;
    float z1 = voice.filtZ1;
    float z2 = voice.filtZ2;

    bool releasing = voice.releasing;
    bool cutting = voice.cutting;
    float relGain = voice.relGain;
    double relElapsed = voice.relElapsedSamples;
    double cutElapsed = voice.cutElapsedSamples;
    const double relFast = voice.relFastSamples;
    const double relSecondEnd = voice.relSecondEndSamples;
    const double relTotal = voice.relTotalSamples;
    const float factor1 = voice.factor1;
    const float factor2 = voice.factor2;
    const float factor3 = voice.factor3;
    const double cutTotal = voice.cutTotalSamples;

    bool finished = false;
    for (int i = 0; i < frames; ++i) {
        const int index = static_cast<int>(position);
        if (index + 2 >= sampleLength) {
            finished = true;
            break;
        }
        const float frac = static_cast<float>(position - index);
        const float xm1 = static_cast<float>(pcm[index > 0 ? index - 1 : 0]);
        const float x0 = static_cast<float>(pcm[index]);
        const float x1 = static_cast<float>(pcm[index + 1]);
        const float x2 = static_cast<float>(pcm[index + 2]);
        const float c0 = -0.5f * xm1 + 1.5f * x0 - 1.5f * x1 + 0.5f * x2;
        const float c1 = xm1 - 2.5f * x0 + 2.0f * x1 - 0.5f * x2;
        const float c2 = -0.5f * xm1 + 0.5f * x1;
        const float interpolated = ((c0 * frac + c1) * frac + c2) * frac + x0;

        const float filtered = b0 * interpolated + z1;
        z1 = b1 * interpolated - a1 * filtered + z2;
        z2 = b2 * interpolated - a2 * filtered;

        if (attack < 1.0f) {
            attack += attackStep;
            if (attack > 1.0f) attack = 1.0f;
        }

        if (releasing) {
            relElapsed += 1.0;
            if (relElapsed < relFast) {
                relGain *= factor1;
            } else if (relElapsed < relSecondEnd) {
                relGain *= factor2;
            } else if (relElapsed < relTotal) {
                relGain *= factor3;
            } else {
                finished = true;
                break;
            }
        }

        float cutMultiplier = 1.0f;
        if (cutting) {
            cutElapsed += 1.0;
            if (cutElapsed >= cutTotal) {
                finished = true;
                break;
            }
            cutMultiplier = 1.0f - static_cast<float>(cutElapsed / cutTotal);
        }

        const float output = filtered * peak * attack * relGain * cutMultiplier;
        mixL[i] += output * panL;
        mixR[i] += output * panR;
        position += increment;
    }

    if (finished) {
        voice.active = false;
        return;
    }
    voice.position = position;
    voice.attackGain = attack;
    voice.filtZ1 = z1;
    voice.filtZ2 = z2;
    voice.relGain = relGain;
    voice.relElapsedSamples = relElapsed;
    voice.cutElapsedSamples = cutElapsed;
    voice.releasing = releasing;
    voice.cutting = cutting;
}

void PianoDsp::applySoftPedal(float* mixL, float* mixR, int frames) {
    const double targetCutoff = softDown_ ? 4300.0 : 20000.0;
    const double targetLevel = softDown_ ? 0.78 : 1.0;
    const double alpha =
        1.0 - std::exp(-static_cast<double>(frames) / (0.030 * outputSampleRate_));
    softCutoff_ = static_cast<float>(softCutoff_ + (targetCutoff - softCutoff_) * alpha);
    softLevel_ = static_cast<float>(softLevel_ + (targetLevel - softLevel_) * alpha);

    softFilter_ = makeLowpass(softCutoff_, 0.707, outputSampleRate_);
    const float b0 = softFilter_.b0;
    const float b1 = softFilter_.b1;
    const float b2 = softFilter_.b2;
    const float a1 = softFilter_.a1;
    const float a2 = softFilter_.a2;
    float z1L = softZ1L_;
    float z2L = softZ2L_;
    float z1R = softZ1R_;
    float z2R = softZ2R_;
    const float level = softLevel_;

    for (int i = 0; i < frames; ++i) {
        const float xl = mixL[i];
        const float yl = b0 * xl + z1L;
        z1L = b1 * xl - a1 * yl + z2L;
        z2L = b2 * xl - a2 * yl;
        mixL[i] = yl * level;

        const float xr = mixR[i];
        const float yr = b0 * xr + z1R;
        z1R = b1 * xr - a1 * yr + z2R;
        z2R = b2 * xr - a2 * yr;
        mixR[i] = yr * level;
    }
    softZ1L_ = z1L;
    softZ2L_ = z2L;
    softZ1R_ = z1R;
    softZ2R_ = z2R;
}

void PianoDsp::triggerClick(int level) {
    ClickVoice* target = nullptr;
    for (ClickVoice& click : clicks_) {
        if (!click.active) {
            target = &click;
            break;
        }
    }
    if (!target) {
        double oldest = -1.0;
        for (ClickVoice& click : clicks_) {
            if (click.ageSamples > oldest) {
                oldest = click.ageSamples;
                target = &click;
            }
        }
    }
    if (!target) return;
    ClickVoice& click = *target;
    click = ClickVoice{};
    click.active = true;
    click.tone = metro_.tone;
    click.level = std::clamp(level, 0, 2);
    click.gain = kLevelScale[click.level] * kClickMaster * metro_.volume;
    click.ageSamples = 0.0;
    click.phase = 0.0;
    click.bodyPhase = 0.0;
    click.noiseState = 0x9E3779B9u ^ static_cast<uint32_t>(voiceClock_ + click.level * 131u);
    const double sr = outputSampleRate_;
    if (click.tone == 1) {
        click.baseFreq = kElectronicFreq[click.level];
        click.env = 1.0f;
        click.envDecay = static_cast<float>(std::pow(0.0001, 1.0 / (0.055 * sr)));
        click.maxAgeSamples = 0.075 * sr;
    } else {
        click.baseFreq = kWoodFreq[click.level];
        click.env = 1.0f;
        click.envDecay = static_cast<float>(std::pow(0.0001, 1.0 / (0.075 * sr)));
        click.bodyEnv = 1.0f;
        click.bodyEnvDecay = static_cast<float>(std::pow(0.0001, 1.0 / (0.060 * sr)));
        click.noiseEnv = 1.0f;
        click.noiseDecay = static_cast<float>(std::pow(0.0001, 1.0 / (0.022 * sr)));
        click.maxAgeSamples = 0.115 * sr;
    }
}

void PianoDsp::renderMetronome(float* left, float* right, int frames) {
    if (!metro_.running && !metroStarted_) {
        bool any = false;
        for (const ClickVoice& click : clicks_) any = any || click.active;
        if (!any) return;
    }
    const double sr = outputSampleRate_;
    const double interval = metroIntervalSamples_;
    const double half = interval * 0.5;
    const int pulsesPerBar = std::max(1, metroPulsesPerBar_);

    for (int i = 0; i < frames; ++i) {
        if (metro_.running) {
            if (metroPendingStart_) {
                metroPendingStart_ = false;
                metroStarted_ = true;
                metroPhaseSamples_ = 0.0;
                metroPulse_ = 0;
                triggerClick(accentLevelForPulse(0));
            } else {
                const double previous = metroPhaseSamples_;
                metroPhaseSamples_ += 1.0;
                if (metro_.subdivision && previous < half && metroPhaseSamples_ >= half) {
                    triggerClick(0);
                }
                if (metroPhaseSamples_ >= interval) {
                    metroPhaseSamples_ -= interval;
                    metroPulse_ = (metroPulse_ + 1) % pulsesPerBar;
                    triggerClick(accentLevelForPulse(metroPulse_));
                }
            }
        }

        float clickSample = 0.0f;
        for (ClickVoice& click : clicks_) {
            if (!click.active) continue;
            click.ageSamples += 1.0;
            if (click.tone == 1) {
                const double freq = click.baseFreq;
                click.phase += kTwoPi * freq / sr;
                if (click.phase > kTwoPi) click.phase -= kTwoPi;
                click.env *= click.envDecay;
                clickSample += static_cast<float>(std::sin(click.phase)) * click.env * click.gain;
            } else {
                const double sweep =
                    0.62 + 0.38 * std::exp(-click.ageSamples / (0.016 * sr));
                click.phase += kTwoPi * click.baseFreq * sweep / sr;
                if (click.phase > kTwoPi) click.phase -= kTwoPi;
                click.bodyPhase += kTwoPi * click.baseFreq * 0.42 / sr;
                if (click.bodyPhase > kTwoPi) click.bodyPhase -= kTwoPi;
                click.env *= click.envDecay;
                click.bodyEnv *= click.bodyEnvDecay;
                click.noiseEnv *= click.noiseDecay;
                const float rawNoise = nextNoise(click.noiseState);
                const float highpassed = rawNoise - click.lastNoise + 0.86f * click.noiseHp;
                click.lastNoise = rawNoise;
                click.noiseHp = highpassed;
                const float main = static_cast<float>(std::sin(click.phase)) * click.env;
                const float body =
                    static_cast<float>(std::sin(click.bodyPhase) + 0.28 * std::sin(click.bodyPhase * 2.0)) *
                    0.24f * click.bodyEnv;
                const float tick = highpassed * 0.34f * click.noiseEnv;
                clickSample += (main + body + tick) * click.gain;
            }
            if (click.ageSamples >= click.maxAgeSamples || click.env < 0.00005f) {
                click.active = false;
            }
        }
        left[i] += clickSample;
        right[i] += clickSample;
    }
}

void PianoDsp::render(float* interleaved, int frames) {
    if (!interleaved || frames <= 0) return;
    ensureBuffers(frames);
    std::memset(mixL_.data(), 0, sizeof(float) * static_cast<size_t>(frames));
    std::memset(mixR_.data(), 0, sizeof(float) * static_cast<size_t>(frames));

    for (Voice& voice : voices_) {
        if (voice.active) renderVoice(voice, mixL_.data(), mixR_.data(), frames);
    }

    applySoftPedal(mixL_.data(), mixR_.data(), frames);

    reverb_.process(mixL_.data(), mixR_.data(), wetL_.data(), wetR_.data(), frames);
    const float wetAlpha =
        static_cast<float>(1.0 - std::exp(-static_cast<double>(frames) / (0.025 * outputSampleRate_)));
    wetMix_ += (wetTarget_ - wetMix_) * wetAlpha;
    for (int i = 0; i < frames; ++i) {
        mixL_[static_cast<size_t>(i)] += wetL_[static_cast<size_t>(i)] * wetMix_;
        mixR_[static_cast<size_t>(i)] += wetR_[static_cast<size_t>(i)] * wetMix_;
    }

    renderMetronome(mixL_.data(), mixR_.data(), frames);

    const float masterAlpha =
        static_cast<float>(1.0 - std::exp(-static_cast<double>(frames) / (0.030 * outputSampleRate_)));
    masterSmoothed_ += (masterTarget_ - masterSmoothed_) * masterAlpha;
    const float master = masterSmoothed_;
    for (int i = 0; i < frames; ++i) {
        const float outL = softLimit(mixL_[static_cast<size_t>(i)] * master);
        const float outR = softLimit(mixR_[static_cast<size_t>(i)] * master);
        interleaved[2 * i] = outL;
        interleaved[2 * i + 1] = outR;
    }
}

int PianoDsp::activeVoiceCount() const {
    int count = 0;
    for (const Voice& voice : voices_) {
        if (voice.active) ++count;
    }
    return count;
}

}  // namespace nocturne
