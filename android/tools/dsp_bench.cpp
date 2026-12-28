#include "piano_dsp.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <string>
#include <vector>

using nocturne::DampMode;
using nocturne::MetronomeConfig;
using nocturne::PianoDsp;
using nocturne::Sample;

namespace {

double sampleToFloat(int16_t value) { return static_cast<double>(value) / 32768.0; }

struct Root {
    const char* name;
    int midi;
};

constexpr Root kRoots[] = {
    {"A0", 21},  {"C1", 24},  {"Ds1", 27}, {"Fs1", 30}, {"A1", 33},
    {"C2", 36},  {"Ds2", 39}, {"Fs2", 42}, {"A2", 45},  {"C3", 48},
    {"Ds3", 51}, {"Fs3", 54}, {"A3", 57},  {"C4", 60},  {"Ds4", 63},
    {"Fs4", 66}, {"A4", 69},  {"C5", 72},  {"Ds5", 75}, {"Fs5", 78},
    {"A5", 81},  {"C6", 84},  {"Ds6", 87}, {"Fs6", 90}, {"A6", 93},
    {"C7", 96},  {"Ds7", 99}, {"Fs7", 102}, {"A7", 105}, {"C8", 108},
};

std::vector<Sample> loadSamples(const std::string& dir) {
    std::vector<Sample> samples;
    for (const Root& root : kRoots) {
        std::ifstream input(dir + "/" + root.name + ".pcm", std::ios::binary);
        if (!input) {
            std::fprintf(stderr, "missing sample %s\n", root.name);
            std::exit(1);
        }
        input.seekg(0, std::ios::end);
        const std::streamsize bytes = input.tellg();
        input.seekg(0, std::ios::beg);
        Sample sample;
        sample.rootMidi = root.midi;
        sample.pcm.resize(static_cast<size_t>(bytes) / sizeof(int16_t));
        input.read(reinterpret_cast<char*>(sample.pcm.data()), bytes);

        const size_t start = static_cast<size_t>(0.015 * 44100.0);
        const size_t end =
            std::min(sample.pcm.size(), static_cast<size_t>(0.235 * 44100.0));
        double energy = 0.0;
        for (size_t i = start; i < end; ++i) {
            const double v = sampleToFloat(sample.pcm[i]);
            energy += v * v;
        }
        const double rms = std::sqrt(energy / std::max<size_t>(1, end - start));
        sample.gainComp = static_cast<float>(
            std::clamp(0.085 / std::max(rms, 1e-5), 0.55, 2.8));
        samples.push_back(std::move(sample));
    }
    return samples;
}

}  // namespace

struct Stats {
    double peak = 0.0;
    double rms = 0.0;
    bool finite = true;
};

Stats measure(const std::vector<float>& buffer, size_t from, size_t to) {
    Stats stats;
    size_t count = 0;
    double energy = 0.0;
    for (size_t i = from; i < to && i < buffer.size(); ++i) {
        const double v = buffer[i];
        if (!std::isfinite(v)) stats.finite = false;
        stats.peak = std::max(stats.peak, std::fabs(v));
        energy += v * v;
        ++count;
    }
    stats.rms = count ? std::sqrt(energy / static_cast<double>(count)) : 0.0;
    return stats;
}

std::vector<float> render(PianoDsp& dsp, double seconds, int sr) {
    const int frames = static_cast<int>(std::lround(seconds * sr));
    std::vector<float> output(static_cast<size_t>(frames) * 2);
    constexpr int block = 192;
    for (int offset = 0; offset < frames; offset += block) {
        const int count = std::min(block, frames - offset);
        dsp.render(output.data() + static_cast<size_t>(offset) * 2, count);
    }
    return output;
}

void printRelease(int midi, DampMode mode) {
    const auto profile = nocturne::releaseProfileFor(midi, mode);
    std::printf("midi %3d mode %d -> fast %.3f settle %.3f total %.3f first %.3f second %.3f\n",
                midi, static_cast<int>(mode), profile.fastSeconds, profile.settleSeconds,
                profile.totalSeconds, profile.firstRatio, profile.secondRatio);
}

void detectClicks(const std::vector<float>& audio, int sr, std::vector<double>& onsets) {
    double envelope = 0.0;
    bool armed = true;
    double lastOnset = -1.0;
    const double attack = 1.0 - std::exp(-1.0 / (0.002 * sr));
    for (size_t i = 0; i < audio.size(); i += 2) {
        const double v = std::fabs(audio[i]);
        envelope += (v - envelope) * attack;
        const double t = static_cast<double>(i / 2) / sr;
        if (envelope > 0.02 && armed && t - lastOnset > 0.06) {
            onsets.push_back(t);
            lastOnset = t;
            armed = false;
        } else if (envelope < 0.008) {
            armed = true;
        }
    }
}

int main(int argc, char** argv) {
    const std::string assets = argc > 1 ? argv[1] : "app/src/main/assets/piano";
    const int sr = 48000;
    std::vector<Sample> samples = loadSamples(assets);
    std::printf("loaded %zu samples\n", samples.size());

    {
        PianoDsp dsp;
        dsp.prepare(sr);
        dsp.setSamples(samples);
        dsp.setMasterVolume(0.72f);
        dsp.setProfile(0);
        dsp.noteOn(60, 0.72f);
        auto held = render(dsp, 0.4, sr);
        Stats s = measure(held, 0, held.size());
        std::printf("single C4 held(0-0.4s): peak %.3f rms %.3f finite=%d voices=%d\n", s.peak,
                    s.rms, s.finite, dsp.activeVoiceCount());

        dsp.noteOff(60);
        auto release = render(dsp, 2.2, sr);
        const double windows[][2] = {{0.0, 0.06},  {0.06, 0.14}, {0.14, 0.26},
                                     {0.26, 0.50}, {0.50, 1.00}, {1.00, 2.00}};
        std::printf("C4 release rms:");
        for (const auto& w : windows) {
            Stats r = measure(release, static_cast<size_t>(w[0] * sr) * 2,
                              static_cast<size_t>(w[1] * sr) * 2);
            std::printf(" %.1f-%.1fs=%.4f", w[0], w[1], r.rms);
        }
        std::printf(" voices=%d\n", dsp.activeVoiceCount());
    }

    for (int profile = 0; profile < 3; ++profile) {
        PianoDsp dsp;
        dsp.prepare(sr);
        dsp.setSamples(samples);
        dsp.setMasterVolume(0.72f);
        dsp.setProfile(profile);
        dsp.noteOn(60, 0.72f);
        render(dsp, 1.0, sr);
        dsp.noteOff(60);
        auto tail = render(dsp, 2.5, sr);
        Stats early = measure(tail, static_cast<size_t>(0.15 * sr) * 2,
                              static_cast<size_t>(0.55 * sr) * 2);
        Stats late = measure(tail, static_cast<size_t>(0.6 * sr) * 2,
                             static_cast<size_t>(1.6 * sr) * 2);
        Stats after = measure(tail, static_cast<size_t>(2.0 * sr) * 2, tail.size());
        std::printf("profile %d tail rms 0.15-0.55s=%.4f 0.6-1.6s=%.4f 2.0-2.5s=%.5f peak=%.3f\n",
                    profile, early.rms, late.rms, after.rms, measure(tail, 0, tail.size()).peak);
    }

    {
        PianoDsp dsp;
        dsp.prepare(sr);
        dsp.setSamples(samples);
        dsp.setMasterVolume(0.72f);
        dsp.setProfile(0);
        const int chord[] = {48, 52, 55, 60, 64, 67};
        for (int midi : chord) dsp.noteOn(midi, 0.82f);
        auto audio = render(dsp, 0.8, sr);
        Stats s = measure(audio, 0, audio.size());
        std::printf("6-note chord: peak %.3f rms %.3f finite=%d\n", s.peak, s.rms, s.finite);
    }

    {
        PianoDsp dsp;
        dsp.prepare(sr);
        dsp.setSamples(samples);
        dsp.setMasterVolume(1.0f);
        dsp.setProfile(1);
        for (int midi = 36; midi <= 84; midi += 2) dsp.noteOn(midi, 1.0f);
        auto audio = render(dsp, 0.8, sr);
        Stats s = measure(audio, 0, audio.size());
        std::printf("25-note fortissimo: peak %.3f rms %.3f finite=%d voices=%d\n", s.peak,
                    s.rms, s.finite, dsp.activeVoiceCount());
    }

    {
        PianoDsp dsp;
        dsp.prepare(sr);
        dsp.setSamples(samples);
        dsp.setMasterVolume(0.72f);
        dsp.setProfile(0);
        dsp.setSustain(true);
        dsp.noteOn(48, 0.72f);
        render(dsp, 0.3, sr);
        dsp.noteOff(48);
        auto heldByPedal = render(dsp, 0.5, sr);
        Stats before = measure(heldByPedal, 0, heldByPedal.size());
        dsp.setSustain(false);
        auto afterPedal = render(dsp, 1.8, sr);
        Stats after = measure(afterPedal, afterPedal.size() - static_cast<size_t>(0.4 * sr) * 2,
                              afterPedal.size());
        std::printf("sustain pedal: rms while held %.4f, after lift+1.4s %.5f, voices=%d\n",
                    before.rms, after.rms, dsp.activeVoiceCount());
    }

    {
        PianoDsp dsp;
        dsp.prepare(sr);
        dsp.setSamples(samples);
        dsp.setMasterVolume(0.72f);
        dsp.setProfile(0);
        dsp.noteOn(60, 0.72f);
        auto normal = render(dsp, 0.4, sr);
        dsp.noteOff(60);
        render(dsp, 1.5, sr);
        dsp.noteOn(60, 0.72f);
        dsp.setSoft(true);
        auto soft = render(dsp, 0.4, sr);
        std::printf("soft pedal: normal rms %.4f / soft rms %.4f\n",
                    measure(normal, 0, normal.size()).rms, measure(soft, 0, soft.size()).rms);
    }

    {
        PianoDsp dsp;
        dsp.prepare(sr);
        dsp.setSamples(samples);
        dsp.setMasterVolume(0.72f);
        MetronomeConfig config;
        config.running = true;
        config.bpm = 120.0f;
        config.signature = 2;
        config.tone = 0;
        config.accent = true;
        dsp.setMetronome(config);
        auto audio = render(dsp, 2.1, sr);
        std::vector<double> onsets;
        detectClicks(audio, sr, onsets);
        std::printf("metronome 4/4 120bpm onsets:");
        for (double t : onsets) std::printf(" %.3f", t);
        std::printf(" peak %.3f\n", measure(audio, 0, audio.size()).peak);
        const auto state = dsp.metronomeState();
        std::printf("metro state: running=%d pulse=%d frac=%.3f swing=%d swingFrac=%.3f\n",
                    state.running, state.pulseIndex, state.pulseFraction, state.swingIndex,
                    state.swingFraction);

        config.signature = 3;
        config.bpm = 60.0f;
        config.subdivision = true;
        config.tone = 1;
        dsp.setMetronome(config);
        auto sixEight = render(dsp, 3.1, sr);
        onsets.clear();
        detectClicks(sixEight, sr, onsets);
        std::printf("metronome 6/8 60bpm + sub onsets count=%zu peak=%.3f\n", onsets.size(),
                    measure(sixEight, 0, sixEight.size()).peak);

        config.running = false;
        dsp.setMetronome(config);
        auto stopped = render(dsp, 0.5, sr);
        std::printf("metronome stopped tail peak=%.5f state.running=%d\n",
                    measure(stopped, stopped.size() - static_cast<size_t>(0.3 * sr) * 2,
                            stopped.size())
                        .peak,
                    dsp.metronomeState().running);
    }

    std::printf("release table:\n");
    for (int midi : {24, 40, 48, 60, 72, 84, 90, 100}) {
        printRelease(midi, DampMode::Key);
    }
    printRelease(60, DampMode::Pedal);
    printRelease(60, DampMode::Sostenuto);
    return 0;
}
