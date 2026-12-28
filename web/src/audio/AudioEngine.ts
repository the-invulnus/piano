import type { AudioProgress, MetronomeTone, SoundProfileId } from '../types';
import { clamp } from './music';

interface SampleRoot {
  file: string;
  midi: number;
}

const SAMPLE_ROOTS: SampleRoot[] = [
  { file: 'A0', midi: 21 },
  { file: 'C1', midi: 24 },
  { file: 'Ds1', midi: 27 },
  { file: 'Fs1', midi: 30 },
  { file: 'A1', midi: 33 },
  { file: 'C2', midi: 36 },
  { file: 'Ds2', midi: 39 },
  { file: 'Fs2', midi: 42 },
  { file: 'A2', midi: 45 },
  { file: 'C3', midi: 48 },
  { file: 'Ds3', midi: 51 },
  { file: 'Fs3', midi: 54 },
  { file: 'A3', midi: 57 },
  { file: 'C4', midi: 60 },
  { file: 'Ds4', midi: 63 },
  { file: 'Fs4', midi: 66 },
  { file: 'A4', midi: 69 },
  { file: 'C5', midi: 72 },
  { file: 'Ds5', midi: 75 },
  { file: 'Fs5', midi: 78 },
  { file: 'A5', midi: 81 },
  { file: 'C6', midi: 84 },
  { file: 'Ds6', midi: 87 },
  { file: 'Fs6', midi: 90 },
  { file: 'A6', midi: 93 },
  { file: 'C7', midi: 96 },
  { file: 'Ds7', midi: 99 },
  { file: 'Fs7', midi: 102 },
  { file: 'A7', midi: 105 },
  { file: 'C8', midi: 108 },
];

const PROFILE_SETTINGS: Record<SoundProfileId, { wet: number; low: number; high: number }> = {
  studio: { wet: 0.15, low: 1.1, high: 0.8 },
  hall: { wet: 0.34, low: 0.5, high: -0.7 },
  chamber: { wet: 0.07, low: 2.0, high: 1.5 },
};

interface Voice {
  midi: number;
  held: boolean;
  gain: GainNode;
  filter: BiquadFilterNode;
  sources: AudioScheduledSourceNode[];
  peakGain: number;
  releasing: boolean;
}

interface LoadedSample {
  buffer: AudioBuffer;
  levelCompensation: number;
}

type DampMode = 'key' | 'pedal' | 'sostenuto' | 'cut' | 'panic';

interface ReleaseProfile {
  fast: number;
  settle: number;
  total: number;
  firstRatio: number;
  secondRatio: number;
}

interface ReleaseRegion extends ReleaseProfile {
  maxMidi: number;
}

const RELEASE_REGIONS: ReleaseRegion[] = [
  { maxMidi: 35, fast: 0.085, settle: 0.26, total: 1.68, firstRatio: 0.34, secondRatio: 0.09 },
  { maxMidi: 47, fast: 0.078, settle: 0.24, total: 1.54, firstRatio: 0.32, secondRatio: 0.085 },
  { maxMidi: 59, fast: 0.07, settle: 0.22, total: 1.4, firstRatio: 0.3, secondRatio: 0.08 },
  { maxMidi: 71, fast: 0.062, settle: 0.19, total: 1.2, firstRatio: 0.28, secondRatio: 0.075 },
  { maxMidi: 83, fast: 0.055, settle: 0.165, total: 1.05, firstRatio: 0.25, secondRatio: 0.068 },
  { maxMidi: 89, fast: 0.048, settle: 0.13, total: 0.8, firstRatio: 0.22, secondRatio: 0.058 },
  { maxMidi: 108, fast: 0.06, settle: 0.34, total: 2.0, firstRatio: 0.88, secondRatio: 0.78 },
];

interface AudioGraph {
  preMaster: GainNode;
  softFilter: BiquadFilterNode;
  softGain: GainNode;
  lowShelf: BiquadFilterNode;
  highShelf: BiquadFilterNode;
  dryGain: GainNode;
  convolver: ConvolverNode;
  wetGain: GainNode;
  mixBus: GainNode;
  compressor: DynamicsCompressorNode;
  masterGain: GainNode;
  metronomeBus: GainNode;
}

type AudioContextConstructor = typeof AudioContext;

export class AudioEngine {
  private context: AudioContext | null = null;
  private graph: AudioGraph | null = null;
  private samples = new Map<number, LoadedSample>();
  private loadingPromise: Promise<void> | null = null;
  private voices = new Map<number, Voice>();
  private noiseBuffer: AudioBuffer | null = null;
  private sustainDown = false;
  private sostenutoVoices = new Set<Voice>();
  private softDown = false;
  private volume = 0.72;
  private metronomeVolume = 0.85;
  private profile: SoundProfileId = 'studio';
  private disposed = false;
  private progressLoaded = 0;

  onProgress?: (progress: AudioProgress) => void;
  onSustainedChange?: (sustainedMidis: Set<number>) => void;

  init(): void {
    try {
      this.ensureContext();
    } catch {
      this.onProgress?.({
        loaded: 0,
        total: SAMPLE_ROOTS.length,
        phase: 'fallback',
      });
    }
  }

  startContext(): AudioContext {
    const context = this.ensureContext();
    if (context.state === 'suspended') {
      void context.resume();
    }
    return context;
  }

  getContext(): AudioContext | null {
    return this.context;
  }

  getSustain(): boolean {
    return this.sustainDown;
  }

  getSoftPedal(): boolean {
    return this.softDown;
  }

  private ensureContext(): AudioContext {
    if (this.disposed) {
      this.disposed = false;
    }
    if (this.context && this.graph) {
      return this.context;
    }

    const extendedWindow = window as typeof window & {
      webkitAudioContext?: AudioContextConstructor;
    };
    const ContextConstructor = window.AudioContext ?? extendedWindow.webkitAudioContext;
    if (!ContextConstructor) {
      throw new Error('Web Audio is not supported by this browser.');
    }

    const context = new ContextConstructor({ latencyHint: 'interactive' });
    this.context = context;
    this.noiseBuffer = this.createNoiseBuffer(context);
    this.graph = this.createGraph(context);
    this.applyVolume();
    this.applyMetronomeVolume();
    this.applyProfile();
    this.applySoftPedal();
    this.loadingPromise = this.loadSamples(context);
    return context;
  }

  private createGraph(context: AudioContext): AudioGraph {
    const preMaster = context.createGain();
    preMaster.gain.value = 1;

    const softFilter = context.createBiquadFilter();
    softFilter.type = 'lowpass';
    softFilter.frequency.value = 20000;
    softFilter.Q.value = 0.5;

    const softGain = context.createGain();
    softGain.gain.value = 1;

    const lowShelf = context.createBiquadFilter();
    lowShelf.type = 'lowshelf';
    lowShelf.frequency.value = 190;

    const highShelf = context.createBiquadFilter();
    highShelf.type = 'highshelf';
    highShelf.frequency.value = 4600;

    const dryGain = context.createGain();
    dryGain.gain.value = 1;

    const convolver = context.createConvolver();
    convolver.normalize = true;
    convolver.buffer = this.createImpulse(context);

    const wetGain = context.createGain();
    wetGain.gain.value = PROFILE_SETTINGS.studio.wet;

    const mixBus = context.createGain();
    mixBus.gain.value = 1;

    const compressor = context.createDynamicsCompressor();
    compressor.threshold.value = -18;
    compressor.knee.value = 18;
    compressor.ratio.value = 3.2;
    compressor.attack.value = 0.005;
    compressor.release.value = 0.25;

    const masterGain = context.createGain();
    masterGain.gain.value = 0.68;

    const metronomeBus = context.createGain();
    metronomeBus.gain.value = 0.86;

    preMaster
      .connect(softFilter)
      .connect(softGain)
      .connect(lowShelf)
      .connect(highShelf);

    highShelf.connect(dryGain).connect(mixBus);
    highShelf.connect(convolver).connect(wetGain).connect(mixBus);
    mixBus.connect(compressor).connect(masterGain).connect(context.destination);
    metronomeBus.connect(masterGain);

    return {
      preMaster,
      softFilter,
      softGain,
      lowShelf,
      highShelf,
      dryGain,
      convolver,
      wetGain,
      mixBus,
      compressor,
      masterGain,
      metronomeBus,
    };
  }

  private createImpulse(context: AudioContext): AudioBuffer {
    const seconds = 3.1;
    const length = Math.floor(context.sampleRate * seconds);
    const impulse = context.createBuffer(2, length, context.sampleRate);
    const earlyReflections = [0.014, 0.023, 0.037, 0.059, 0.083, 0.127];

    for (let channel = 0; channel < 2; channel += 1) {
      const data = impulse.getChannelData(channel);
      for (let index = 0; index < length; index += 1) {
        const position = index / length;
        const decay = Math.pow(1 - position, 2.75);
        const diffusion = Math.sin(Math.PI * position) * 0.35 + 0.65;
        data[index] = (Math.random() * 2 - 1) * decay * diffusion * 0.58;
      }

      earlyReflections.forEach((secondsDelay, reflectionIndex) => {
        const sampleIndex = Math.floor(
          secondsDelay * context.sampleRate * (channel === 0 ? 1 : 1.07),
        );
        if (sampleIndex < length) {
          const sign = (reflectionIndex + channel) % 2 === 0 ? 1 : -1;
          data[sampleIndex] += sign * (0.28 / (reflectionIndex + 1));
        }
      });
    }

    return impulse;
  }

  private createNoiseBuffer(context: AudioContext): AudioBuffer {
    const length = Math.floor(context.sampleRate * 0.12);
    const buffer = context.createBuffer(1, length, context.sampleRate);
    const data = buffer.getChannelData(0);
    for (let index = 0; index < length; index += 1) {
      data[index] = Math.random() * 2 - 1;
    }
    return buffer;
  }

  private async loadSamples(context: AudioContext): Promise<void> {
    const total = SAMPLE_ROOTS.length;
    this.progressLoaded = 0;
    this.onProgress?.({ loaded: 0, total, phase: 'loading' });
    const base = import.meta.env.BASE_URL || '/';

    await Promise.allSettled(
      SAMPLE_ROOTS.map(async (sample) => {
        try {
          const response = await fetch(`${base}audio/piano/${sample.file}.mp3`);
          if (!response.ok) throw new Error(`Sample ${sample.file} failed.`);
          const data = await response.arrayBuffer();
          const decoded = await context.decodeAudioData(data);
          if (!this.disposed) {
            const buffer = createStableMonoSample(decoded, context);
            const rms = measureSampleRms(buffer);
            const levelCompensation = clamp(0.085 / Math.max(0.008, rms), 0.55, 2.8);
            this.samples.set(sample.midi, { buffer, levelCompensation });
          }
        } catch {
          // A missing sample simply falls back to the nearest available sample or synthesis.
        } finally {
          this.progressLoaded += 1;
          this.onProgress?.({
            loaded: this.progressLoaded,
            total,
            phase: this.progressLoaded === total ? (this.samples.size > 20 ? 'ready' : 'fallback') : 'loading',
          });
        }
      }),
    );
  }

  private nearestSample(midi: number): (LoadedSample & { rootMidi: number }) | null {
    if (this.samples.size === 0) return null;
    let selectedMidi = -1;
    let smallestDistance = Number.POSITIVE_INFINITY;
    this.samples.forEach((_sample, rootMidi) => {
      const distance = Math.abs(rootMidi - midi);
      if (distance < smallestDistance) {
        smallestDistance = distance;
        selectedMidi = rootMidi;
      }
    });
    const sample = this.samples.get(selectedMidi) as LoadedSample | undefined;
    return sample ? { ...sample, rootMidi: selectedMidi } : null;
  }

  noteOn(midi: number, velocity = 0.72): void {
    const context = this.ensureContext();
    const graph = this.graph;
    if (!graph) return;
    if (context.state === 'suspended') {
      void context.resume();
    }

    const previousVoice = this.voices.get(midi);
    if (previousVoice) {
      this.dampVoice(previousVoice, 'cut');
    }

    const now = context.currentTime;
    const safeVelocity = clamp(velocity, 0.05, 1);
    const sample = this.nearestSample(midi);
    const filter = context.createBiquadFilter();
    filter.type = 'lowpass';
    filter.frequency.setValueAtTime(2500 + 15000 * Math.pow(safeVelocity, 1.25), now);
    filter.Q.value = 0.42;

    const gain = context.createGain();
    const basePeakGain = 0.34 + 1.15 * Math.pow(safeVelocity, 1.4);
    const peakGain = basePeakGain * (sample?.levelCompensation ?? 1);
    gain.gain.setValueAtTime(0.0001, now);
    gain.gain.linearRampToValueAtTime(peakGain, now + 0.006);

    const panner = context.createStereoPanner();
    panner.pan.setValueAtTime(clamp(((midi - 64) / 44) * 0.28, -0.24, 0.26), now);
    filter.connect(gain).connect(panner).connect(graph.preMaster);

    const sources: AudioScheduledSourceNode[] = [];
    if (sample) {
      const source = context.createBufferSource();
      source.buffer = sample.buffer;
      source.playbackRate.setValueAtTime(Math.pow(2, (midi - sample.rootMidi) / 12), now);
      source.connect(filter);
      source.start(now);
      sources.push(source);
    } else {
      const frequency = 440 * Math.pow(2, (midi - 69) / 12);
      const partials: Array<[ratio: number, amplitude: number, type: OscillatorType]> = [
        [1, 0.64, 'triangle'],
        [2.002, 0.19, 'sine'],
        [3.006, 0.1, 'sine'],
        [4.012, 0.05, 'sine'],
        [5.02, 0.025, 'sine'],
      ];
      partials.forEach(([ratio, amplitude, type]) => {
        const oscillator = context.createOscillator();
        const partialGain = context.createGain();
        oscillator.type = type;
        oscillator.frequency.setValueAtTime(frequency * ratio, now);
        partialGain.gain.setValueAtTime(amplitude, now);
        partialGain.gain.exponentialRampToValueAtTime(0.0001, now + 2.5 / Math.sqrt(ratio));
        oscillator.connect(partialGain).connect(filter);
        oscillator.start(now);
        oscillator.stop(now + 2.8);
        sources.push(oscillator);
      });
    }

    const voice: Voice = {
      midi,
      held: true,
      gain,
      filter,
      sources,
      peakGain,
      releasing: false,
    };
    this.voices.set(midi, voice);

    const primarySource = sources[0];
    if (primarySource) {
      primarySource.addEventListener(
        'ended',
        () => {
          if (this.voices.get(midi) === voice) {
            this.voices.delete(midi);
            this.sostenutoVoices.delete(voice);
            this.emitSustained();
          }
        },
        { once: true },
      );
    }
    this.emitSustained();
  }

  noteOff(midi: number): void {
    const voice = this.voices.get(midi);
    if (!voice) return;
    voice.held = false;
    if (!this.sustainDown && !this.sostenutoVoices.has(voice)) {
      this.dampVoice(voice, 'key');
    } else {
      this.emitSustained();
    }
  }

  private dampVoice(voice: Voice, mode: DampMode): void {
    const context = this.context;
    if (!context) return;
    if (voice.releasing && mode !== 'cut' && mode !== 'panic') return;

    const now = context.currentTime;
    try {
      const currentLevel = Math.max(
        0.0001,
        Math.min(voice.peakGain, voice.gain.gain.value),
      );
      voice.gain.gain.cancelScheduledValues(now);
      voice.gain.gain.setValueAtTime(currentLevel, now);

      let stopAt: number;
      if (mode === 'cut' || mode === 'panic') {
        const seconds = mode === 'cut' ? 0.025 : 0.06;
        voice.gain.gain.exponentialRampToValueAtTime(0.0001, now + seconds);
        stopAt = now + seconds + 0.05;
      } else {
        const profile = getReleaseProfile(voice.midi, mode);
        const firstLevel = Math.max(0.0001, currentLevel * profile.firstRatio);
        const secondLevel = Math.max(
          0.00012,
          Math.min(firstLevel * 0.98, currentLevel * profile.secondRatio),
        );
        voice.gain.gain.exponentialRampToValueAtTime(firstLevel, now + profile.fast);
        voice.gain.gain.exponentialRampToValueAtTime(
          secondLevel,
          now + profile.fast + profile.settle,
        );
        voice.gain.gain.exponentialRampToValueAtTime(0.0001, now + profile.total);
        stopAt = now + profile.total + 0.08;
      }

      voice.releasing = true;
      voice.sources.forEach((source) => {
        try {
          source.stop(stopAt);
        } catch {
          // A one-shot source can only be stopped once.
        }
      });
    } catch {
      // The voice may have already been disconnected.
    }
    if (this.voices.get(voice.midi) === voice) {
      this.voices.delete(voice.midi);
    }
    this.sostenutoVoices.delete(voice);
    this.emitSustained();
  }

  private emitSustained(): void {
    if (!this.onSustainedChange) return;
    const sustained = new Set<number>();
    this.voices.forEach((voice) => {
      if (!voice.held && !voice.releasing && (this.sustainDown || this.sostenutoVoices.has(voice))) {
        sustained.add(voice.midi);
      }
    });
    this.onSustainedChange(sustained);
  }

  setSustain(down: boolean): void {
    this.sustainDown = down;
    if (!down) {
      this.voices.forEach((voice) => {
        if (!voice.held && !this.sostenutoVoices.has(voice)) {
          this.dampVoice(voice, 'pedal');
        }
      });
    }
    this.emitSustained();
  }

  setSostenuto(down: boolean): void {
    if (down) {
      this.sostenutoVoices = new Set([...this.voices.values()].filter((voice) => voice.held));
      this.emitSustained();
      return;
    }

    const released = [...this.sostenutoVoices];
    this.sostenutoVoices.clear();
    released.forEach((voice) => {
      if (this.voices.get(voice.midi) === voice && !voice.held && !this.sustainDown) {
        this.dampVoice(voice, 'sostenuto');
      }
    });
    this.emitSustained();
  }

  setSoftPedal(down: boolean): void {
    this.softDown = down;
    this.applySoftPedal();
  }

  private applySoftPedal(): void {
    const context = this.context;
    const graph = this.graph;
    if (!context || !graph) return;
    const now = context.currentTime;
    graph.softFilter.frequency.cancelScheduledValues(now);
    graph.softFilter.frequency.setTargetAtTime(downOrRate(this.softDown), now, 0.045);
    graph.softGain.gain.setTargetAtTime(this.softDown ? 0.78 : 1, now, 0.045);
  }

  setVolume(value: number): void {
    this.volume = clamp(value, 0, 1);
    this.applyVolume();
  }

  private applyVolume(): void {
    const graph = this.graph;
    const context = this.context;
    if (!graph || !context) return;
    const target = Math.pow(this.volume, 1.25);
    graph.masterGain.gain.setTargetAtTime(target, context.currentTime, 0.025);
  }

  setMetronomeVolume(value: number): void {
    this.metronomeVolume = clamp(value, 0, 1);
    this.applyMetronomeVolume();
  }

  private applyMetronomeVolume(): void {
    const graph = this.graph;
    const context = this.context;
    if (!graph || !context) return;
    const target = Math.pow(this.metronomeVolume, 1.15);
    graph.metronomeBus.gain.setTargetAtTime(target, context.currentTime, 0.02);
  }

  setProfile(profile: SoundProfileId): void {
    this.profile = profile;
    this.applyProfile();
  }

  private applyProfile(): void {
    const graph = this.graph;
    const context = this.context;
    if (!graph || !context) return;
    const settings = PROFILE_SETTINGS[this.profile];
    const now = context.currentTime;
    graph.wetGain.gain.setTargetAtTime(settings.wet, now, 0.08);
    graph.lowShelf.gain.setTargetAtTime(settings.low, now, 0.08);
    graph.highShelf.gain.setTargetAtTime(settings.high, now, 0.08);
  }

  scheduleClick(
    when: number,
    accentLevel: 0 | 1 | 2,
    tone: MetronomeTone,
    gainScale = 1,
  ): () => void {
    const noop = () => undefined;
    const context = this.ensureContext();
    const graph = this.graph;
    if (!graph) return noop;
    if (context.state === 'suspended') {
      void context.resume();
    }

    const safeWhen = Math.max(when, context.currentTime + 0.003);
    const output = context.createGain();
    output.connect(graph.metronomeBus);
    const scale = (accentLevel === 2 ? 0.72 : accentLevel === 1 ? 0.54 : 0.4) * gainScale;

    if (tone === 'electronic') {
      const oscillator = context.createOscillator();
      oscillator.type = 'sine';
      oscillator.frequency.setValueAtTime(accentLevel === 2 ? 1760 : accentLevel === 1 ? 1320 : 990, safeWhen);
      const envelope = context.createGain();
      envelope.gain.setValueAtTime(0.0001, safeWhen);
      envelope.gain.linearRampToValueAtTime(scale, safeWhen + 0.003);
      envelope.gain.exponentialRampToValueAtTime(0.0001, safeWhen + 0.055);
      oscillator.connect(envelope).connect(output);
      oscillator.start(safeWhen);
      oscillator.stop(safeWhen + 0.07);
      return () => stopSources([oscillator]);
    }

    const baseFrequency = accentLevel === 2 ? 1260 : accentLevel === 1 ? 1030 : 860;
    const oscillator = context.createOscillator();
    oscillator.type = 'sine';
    oscillator.frequency.setValueAtTime(baseFrequency, safeWhen);
    oscillator.frequency.exponentialRampToValueAtTime(baseFrequency * 0.62, safeWhen + 0.05);
    const body = context.createOscillator();
    body.type = 'triangle';
    body.frequency.setValueAtTime(baseFrequency * 0.42, safeWhen);

    const envelope = context.createGain();
    envelope.gain.setValueAtTime(0.0001, safeWhen);
    envelope.gain.linearRampToValueAtTime(scale, safeWhen + 0.002);
    envelope.gain.exponentialRampToValueAtTime(0.0001, safeWhen + 0.075);
    const bodyGain = context.createGain();
    bodyGain.gain.setValueAtTime(0.34, safeWhen);
    bodyGain.gain.exponentialRampToValueAtTime(0.0001, safeWhen + 0.06);

    oscillator.connect(envelope).connect(output);
    body.connect(bodyGain).connect(output);
    oscillator.start(safeWhen);
    body.start(safeWhen);
    oscillator.stop(safeWhen + 0.09);
    body.stop(safeWhen + 0.08);

    const sources: AudioScheduledSourceNode[] = [oscillator, body];
    const noise = this.noiseBuffer;
    if (noise) {
      const tick = context.createBufferSource();
      tick.buffer = noise;
      const filter = context.createBiquadFilter();
      filter.type = 'highpass';
      filter.frequency.value = 2100;
      const tickGain = context.createGain();
      tickGain.gain.setValueAtTime(scale * 0.34, safeWhen);
      tickGain.gain.exponentialRampToValueAtTime(0.0001, safeWhen + 0.022);
      tick.connect(filter).connect(tickGain).connect(output);
      tick.start(safeWhen);
      tick.stop(safeWhen + 0.03);
      sources.push(tick);
    }
    return () => stopSources(sources);
  }

  panic(): void {
    this.sustainDown = false;
    this.sostenutoVoices.clear();
    this.softDown = false;
    this.applySoftPedal();
    this.voices.forEach((voice) => this.dampVoice(voice, 'panic'));
    this.emitSustained();
  }

  async close(): Promise<void> {
    this.disposed = true;
    this.voices.forEach((voice) => {
      voice.sources.forEach((source) => {
        try {
          source.stop();
        } catch {
          // Already stopped.
        }
      });
    });
    this.voices.clear();
    this.samples.clear();
    const context = this.context;
    this.context = null;
    this.graph = null;
    if (context && context.state !== 'closed') {
      await context.close();
    }
  }

  waitForSamples(): Promise<void> {
    this.ensureContext();
    return this.loadingPromise ?? Promise.resolve();
  }
}

function downOrRate(down: boolean): number {
  return down ? 4300 : 20000;
}

function getReleaseProfile(midi: number, mode: DampMode): ReleaseProfile {
  const region =
    RELEASE_REGIONS.find((entry) => midi <= entry.maxMidi) ??
    RELEASE_REGIONS[RELEASE_REGIONS.length - 1];
  let timeScale = 1;
  let ratioBoost = 0;
  if (mode === 'pedal') {
    timeScale = 1.12;
    ratioBoost = 0.05;
  } else if (mode === 'sostenuto') {
    timeScale = 1.06;
    ratioBoost = 0.02;
  }
  return {
    fast: region.fast * timeScale,
    settle: region.settle * timeScale,
    total: region.total * timeScale,
    firstRatio: Math.min(0.94, region.firstRatio + ratioBoost),
    secondRatio: Math.min(0.9, region.secondRatio + ratioBoost * 0.4),
  };
}

function stopSources(sources: AudioScheduledSourceNode[]): void {
  sources.forEach((source) => {
    try {
      source.stop();
    } catch {
      // Scheduled sources may have already finished.
    }
  });
}

function measureSampleRms(buffer: AudioBuffer): number {
  const data = buffer.getChannelData(0);
  const start = Math.min(data.length, Math.floor(buffer.sampleRate * 0.015));
  const end = Math.min(data.length, start + Math.floor(buffer.sampleRate * 0.22));
  let sum = 0;
  for (let index = start; index < end; index += 1) {
    sum += data[index] * data[index];
  }
  return Math.sqrt(sum / Math.max(1, end - start));
}

function createStableMonoSample(buffer: AudioBuffer, context: AudioContext): AudioBuffer {
  const left = buffer.getChannelData(0);
  if (buffer.numberOfChannels === 1) {
    const mono = context.createBuffer(1, buffer.length, buffer.sampleRate);
    mono.getChannelData(0).set(left);
    return mono;
  }

  const right = buffer.getChannelData(1);
  const start = Math.min(buffer.length, Math.floor(buffer.sampleRate * 0.015));
  const end = Math.min(buffer.length, start + Math.floor(buffer.sampleRate * 0.25));
  let leftEnergy = 0;
  let rightEnergy = 0;
  for (let index = start; index < end; index += 1) {
    leftEnergy += left[index] * left[index];
    rightEnergy += right[index] * right[index];
  }

  const mono = context.createBuffer(1, buffer.length, buffer.sampleRate);
  mono.getChannelData(0).set(rightEnergy > leftEnergy ? right : left);
  return mono;
}
