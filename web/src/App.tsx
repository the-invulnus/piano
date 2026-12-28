import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  BookOpen,
  Check,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  Headphones,
  Keyboard,
  ListMusic,
  SlidersHorizontal,
  Square,
  Volume2,
  VolumeX,
} from 'lucide-react';
import { AudioEngine } from './audio/AudioEngine';
import { downloadMidi } from './audio/midiExport';
import {
  clamp,
  formatClock,
  getNoteTimbre,
  midiToName,
  midiToWhiteIndex,
  TOTAL_WHITE_KEYS,
} from './audio/music';
import { Metronome } from './components/Metronome';
import { KeyboardGuideModal, RecordingsModal } from './components/Modals';
import { Piano } from './components/Piano';
import { RecorderCard } from './components/RecorderCard';
import { Songbook } from './components/Songbook';
import {
  buildKeyMap,
  KEYBOARD_BASE_MIDI,
  MAX_OCTAVE_SHIFT,
  MIN_OCTAVE_SHIFT,
} from './data/keyboardMap';
import { SONGS } from './data/songs';
import type {
  AudioProgress,
  KeyLabelMode,
  PedalType,
  PerformanceEvent,
  Song,
  SoundProfileId,
  Take,
} from './types';

type PedalSource = 'keyboard' | 'latch' | 'take';
type Modal = 'keys' | 'recordings' | null;
type NavSection = 'stage' | 'tools' | 'songbook' | 'recordings';

interface ToastState {
  message: string;
  undoLabel?: string;
  onUndo?: () => void;
}

interface SongPlaybackRunner {
  song: Song;
  timers: number[];
  endTimer: number;
  progressTimer: number;
  openCounts: Map<number, number>;
  startedWallAt: number;
  startOffsetMs: number;
  durationMs: number;
  speed: number;
}

interface TakePlaybackRunner {
  take: Take;
  timers: number[];
  endTimer: number;
  progressTimer: number;
  openCounts: Map<number, number>;
  startedWallAt: number;
  startOffsetMs: number;
  durationMs: number;
}

const SOUND_PROFILES: Array<{
  id: SoundProfileId;
  name: string;
  english: string;
  description: string;
}> = [
  { id: 'studio', name: '录音棚', english: 'Studio', description: '均衡通透，细节清晰' },
  { id: 'hall', name: '音乐厅', english: 'Concert Hall', description: '混响宽广，空气感更足' },
  { id: 'chamber', name: '近场', english: 'Chamber', description: '贴耳饱满，琴体共鸣更近' },
];

const LABEL_MODE_OPTIONS: Array<{ id: KeyLabelMode; label: string }> = [
  { id: 'c-only', label: '仅 C' },
  { id: 'all', label: '全音名' },
  { id: 'solfege', label: '唱名' },
  { id: 'clean', label: '简洁' },
];

const TAKES_STORAGE_KEY = 'nocturne:takes:v1';
const TAKE_COUNTER_KEY = 'nocturne:takeCounter:v1';
const MAX_TAKES = 12;

function loadStoredTakes(): Take[] {
  try {
    const raw = window.localStorage.getItem(TAKES_STORAGE_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw) as unknown;
    if (!Array.isArray(parsed)) return [];
    return parsed.filter(
      (item): item is Take =>
        typeof item === 'object' &&
        item !== null &&
        typeof (item as Take).id === 'string' &&
        Array.isArray((item as Take).events),
    );
  } catch {
    return [];
  }
}

function loadTakeCounter(existingTakes: Take[]): number {
  let maxFromNames = 0;
  existingTakes.forEach((take) => {
    const match = take.name.match(/(\d+)$/);
    if (match) {
      const num = Number(match[1]);
      if (Number.isFinite(num) && num > maxFromNames) {
        maxFromNames = num;
      }
    }
  });
  try {
    const raw = window.localStorage.getItem(TAKE_COUNTER_KEY);
    const stored = raw ? Number(raw) : 0;
    return Math.max(Number.isFinite(stored) ? stored : 0, maxFromNames);
  } catch {
    return maxFromNames;
  }
}

function getInitialVisibleWhiteCount(): number {
  if (typeof window === 'undefined') return 22;
  return window.innerWidth <= 720 ? 15 : 22;
}

export default function App() {
  const engineRef = useRef<AudioEngine | null>(null);
  if (!engineRef.current) {
    engineRef.current = new AudioEngine();
  }
  const engine = engineRef.current;

  const [audioProgress, setAudioProgress] = useState<AudioProgress>({
    loaded: 0,
    total: 30,
    phase: 'loading',
  });
  const [octaveShift, setOctaveShift] = useState(0);
  const octaveShiftRef = useRef(octaveShift);
  octaveShiftRef.current = octaveShift;

  const [visibleWhiteCount, setVisibleWhiteCount] = useState<number>(getInitialVisibleWhiteCount);
  const [startWhiteIndex, setStartWhiteIndex] = useState<number>(16); // C3
  const viewportRef = useRef({ startWhiteIndex, visibleWhiteCount });
  viewportRef.current = { startWhiteIndex, visibleWhiteCount };
  const lastManualPanAtRef = useRef(0);

  const [labelMode, setLabelMode] = useState<KeyLabelMode>('c-only');
  const [showKeyHints, setShowKeyHints] = useState(true);
  const [baseVelocity, setBaseVelocity] = useState(72);
  const [profile, setProfile] = useState<SoundProfileId>('studio');
  const [volume, setVolume] = useState(72);
  const [soundMenuOpen, setSoundMenuOpen] = useState(false);
  const soundMenuRef = useRef<HTMLDivElement>(null);
  const soundTriggerRef = useRef<HTMLButtonElement>(null);
  const soundMenuOpenRef = useRef(soundMenuOpen);
  soundMenuOpenRef.current = soundMenuOpen;

  const [userHeldNotes, setUserHeldNotes] = useState<Set<number>>(new Set());
  const [songHeldNotes, setSongHeldNotes] = useState<Set<number>>(new Set());
  const [sustainedNotes, setSustainedNotes] = useState<Set<number>>(new Set());
  const userHeldCountsRef = useRef(new Map<number, number>());
  const songHeldCountsRef = useRef(new Map<number, number>());
  const keyboardHeldRef = useRef(new Map<string, number>());
  const heldShiftsRef = useRef(new Set<string>());

  const [pedalState, setPedalState] = useState<Record<PedalType, boolean>>({
    soft: false,
    sostenuto: false,
    sustain: false,
  });
  const [pedalLatched, setPedalLatched] = useState<Record<PedalType, boolean>>({
    soft: false,
    sostenuto: false,
    sustain: false,
  });
  const pedalStateRef = useRef(pedalState);
  const pedalSourcesRef = useRef<Record<PedalType, Set<PedalSource>>>({
    soft: new Set(),
    sostenuto: new Set(),
    sustain: new Set(),
  });

  const [metronomeOn, setMetronomeOn] = useState(false);
  const [metroBpm, setMetroBpm] = useState(88);
  const metroBpmRef = useRef(metroBpm);
  metroBpmRef.current = metroBpm;

  const [modal, setModal] = useState<Modal>(null);
  const [activeNav, setActiveNav] = useState<NavSection>('stage');
  const [toast, setToast] = useState<ToastState | null>(null);
  const toastTimerRef = useRef<number | null>(null);

  // Songbook playback state
  const [activeSongId, setActiveSongId] = useState<string | null>(null);
  const activeSongRef = useRef<string | null>(null);
  const [songPlaying, setSongPlaying] = useState(false);
  const songPlayingRef = useRef(false);
  const [songPositionMs, setSongPositionMs] = useState(0);
  const songPositionRef = useRef(0);
  const [songDurationMs, setSongDurationMs] = useState(0);
  const [songSpeed, setSongSpeed] = useState(1);
  const songSpeedRef = useRef(1);
  songSpeedRef.current = songSpeed;
  const [songLoop, setSongLoop] = useState(false);
  const songLoopRef = useRef(false);
  songLoopRef.current = songLoop;
  const songRunnerRef = useRef<SongPlaybackRunner | null>(null);

  // Recorder & Takes state
  const [takes, setTakes] = useState<Take[]>(() => loadStoredTakes());
  const takesRef = useRef(takes);
  takesRef.current = takes;
  const takeCounterRef = useRef<number>(loadTakeCounter(takes));

  const [playingTakeId, setPlayingTakeId] = useState<string | null>(null);
  const playingTakeRef = useRef<string | null>(null);
  const [takePlaying, setTakePlaying] = useState(false);
  const takePlayingRef = useRef(false);
  const [takePositionMs, setTakePositionMs] = useState(0);
  const takePositionRef = useRef(0);
  const [takeDurationMs, setTakeDurationMs] = useState(0);
  const takeRunnerRef = useRef<TakePlaybackRunner | null>(null);

  const [isRecording, setIsRecording] = useState(false);
  const [recordingArmed, setRecordingArmed] = useState(false);
  const [recordingElapsed, setRecordingElapsed] = useState(0);
  const recordingRef = useRef(false);
  const recordingArmedRef = useRef(false);
  const recordingStartRef = useRef(0);
  const recordingEventsRef = useRef<PerformanceEvent[]>([]);
  const recordingOpenRef = useRef(new Map<number, number>());
  const recordingNoteCountRef = useRef(0);

  const showToast = useCallback(
    (message: string, options?: { undoLabel?: string; onUndo?: () => void; durationMs?: number }) => {
      setToast({
        message,
        undoLabel: options?.undoLabel,
        onUndo: options?.onUndo,
      });
      if (toastTimerRef.current) window.clearTimeout(toastTimerRef.current);
      toastTimerRef.current = window.setTimeout(
        () => setToast(null),
        options?.durationMs ?? (options?.onUndo ? 5_200 : 2_800),
      );
    },
    [],
  );

  const handleViewportChange = useCallback(
    (nextStart: number, nextCount: number, isUserInteraction = false) => {
      const clampedCount = clamp(nextCount, 12, TOTAL_WHITE_KEYS);
      const maxStart = Math.max(0, TOTAL_WHITE_KEYS - clampedCount);
      const clampedStart = clamp(nextStart, 0, maxStart);
      if (isUserInteraction) {
        lastManualPanAtRef.current = performance.now();
      }
      setVisibleWhiteCount(clampedCount);
      setStartWhiteIndex(clampedStart);
    },
    [],
  );

  const ensureMidiVisible = useCallback((midi: number, respectManualCooldown = true) => {
    if (respectManualCooldown && performance.now() - lastManualPanAtRef.current < 2_600) {
      return;
    }
    const { startWhiteIndex: curStart, visibleWhiteCount: curCount } = viewportRef.current;
    const wIdx = midiToWhiteIndex(midi);
    const maxStart = Math.max(0, TOTAL_WHITE_KEYS - curCount);
    if (wIdx < curStart) {
      setStartWhiteIndex(clamp(wIdx - 2, 0, maxStart));
    } else if (wIdx >= curStart + curCount) {
      setStartWhiteIndex(clamp(wIdx - curCount + 3, 0, maxStart));
    }
  }, []);

  const applyPedal = useCallback(
    (pedal: PedalType, source: PedalSource, down: boolean) => {
      const sources = pedalSourcesRef.current[pedal];
      const wasDown = sources.size > 0;
      if (down) {
        sources.add(source);
      } else {
        sources.delete(source);
      }
      if (source === 'latch') {
        setPedalLatched((prev) => ({ ...prev, [pedal]: down }));
      }
      const isDown = sources.size > 0;
      if (wasDown === isDown) return;

      pedalStateRef.current = { ...pedalStateRef.current, [pedal]: isDown };
      setPedalState(pedalStateRef.current);

      if (pedal === 'soft') {
        engine.setSoftPedal(isDown);
      } else if (pedal === 'sostenuto') {
        engine.setSostenuto(isDown);
      } else {
        engine.setSustain(isDown);
      }

      if (recordingRef.current && !recordingArmedRef.current && source !== 'take') {
        recordingEventsRef.current.push({
          type: pedal,
          t: Math.max(0, performance.now() - recordingStartRef.current),
          down: isDown,
        });
      }
    },
    [engine],
  );

  const togglePedalLatch = useCallback(
    (pedal: PedalType) => {
      const isLatched = pedalSourcesRef.current[pedal].has('latch');
      applyPedal(pedal, 'latch', !isLatched);
    },
    [applyPedal],
  );

  const incrementUserHeld = useCallback(
    (midi: number, velocity: number) => {
      engine.noteOn(midi, velocity);
      const current = userHeldCountsRef.current.get(midi) ?? 0;
      userHeldCountsRef.current.set(midi, current + 1);
      if (current === 0) {
        setUserHeldNotes(new Set(userHeldCountsRef.current.keys()));
      }
    },
    [engine],
  );

  const decrementUserHeld = useCallback(
    (midi: number) => {
      const current = userHeldCountsRef.current.get(midi) ?? 0;
      if (current <= 0) return;
      if (current === 1) {
        userHeldCountsRef.current.delete(midi);
        setUserHeldNotes(new Set(userHeldCountsRef.current.keys()));
        if ((songHeldCountsRef.current.get(midi) ?? 0) === 0) {
          engine.noteOff(midi);
        }
      } else {
        userHeldCountsRef.current.set(midi, current - 1);
      }
    },
    [engine],
  );

  const incrementSongHeld = useCallback(
    (midi: number, velocity: number) => {
      engine.noteOn(midi, velocity);
      const current = songHeldCountsRef.current.get(midi) ?? 0;
      songHeldCountsRef.current.set(midi, current + 1);
      if (current === 0) {
        setSongHeldNotes(new Set(songHeldCountsRef.current.keys()));
      }
      ensureMidiVisible(midi, true);
    },
    [engine, ensureMidiVisible],
  );

  const decrementSongHeld = useCallback(
    (midi: number) => {
      const current = songHeldCountsRef.current.get(midi) ?? 0;
      if (current <= 0) return;
      if (current === 1) {
        songHeldCountsRef.current.delete(midi);
        setSongHeldNotes(new Set(songHeldCountsRef.current.keys()));
        if ((userHeldCountsRef.current.get(midi) ?? 0) === 0) {
          engine.noteOff(midi);
        }
      } else {
        songHeldCountsRef.current.set(midi, current - 1);
      }
    },
    [engine],
  );

  const clearSongTimersAndNotes = useCallback(() => {
    const runner = songRunnerRef.current;
    if (!runner) return;
    runner.timers.forEach((timer) => window.clearTimeout(timer));
    window.clearTimeout(runner.endTimer);
    window.clearInterval(runner.progressTimer);
    runner.openCounts.forEach((count, midi) => {
      for (let i = 0; i < count; i += 1) decrementSongHeld(midi);
    });
    songRunnerRef.current = null;
  }, [decrementSongHeld]);

  const stopSongPlayback = useCallback(() => {
    clearSongTimersAndNotes();
    activeSongRef.current = null;
    songPlayingRef.current = false;
    songPositionRef.current = 0;
    setActiveSongId(null);
    setSongPlaying(false);
    setSongPositionMs(0);
    setSongDurationMs(0);
  }, [clearSongTimersAndNotes]);

  const clearTakeTimersAndNotes = useCallback(() => {
    const runner = takeRunnerRef.current;
    if (!runner) return;
    runner.timers.forEach((timer) => window.clearTimeout(timer));
    window.clearTimeout(runner.endTimer);
    window.clearInterval(runner.progressTimer);
    runner.openCounts.forEach((count, midi) => {
      for (let i = 0; i < count; i += 1) decrementSongHeld(midi);
    });
    applyPedal('sustain', 'take', false);
    applyPedal('sostenuto', 'take', false);
    applyPedal('soft', 'take', false);
    takeRunnerRef.current = null;
  }, [applyPedal, decrementSongHeld]);

  const stopTakePlayback = useCallback(() => {
    clearTakeTimersAndNotes();
    playingTakeRef.current = null;
    takePlayingRef.current = false;
    takePositionRef.current = 0;
    setPlayingTakeId(null);
    setTakePlaying(false);
    setTakePositionMs(0);
    setTakeDurationMs(0);
  }, [clearTakeTimersAndNotes]);

  const scheduleSongFrom = useCallback(
    (song: Song, startOffsetMs: number, speed: number) => {
      clearSongTimersAndNotes();

      const beatMs = 60_000 / song.bpm;
      const durationMs = song.totalBeats * beatMs;
      const safeOffset = clamp(startOffsetMs, 0, durationMs);
      const startedWallAt = performance.now();

      const runner: SongPlaybackRunner = {
        song,
        timers: [],
        endTimer: 0,
        progressTimer: 0,
        openCounts: new Map(),
        startedWallAt,
        startOffsetMs: safeOffset,
        durationMs,
        speed,
      };
      songRunnerRef.current = runner;
      activeSongRef.current = song.id;
      songPlayingRef.current = true;
      songPositionRef.current = safeOffset;
      setActiveSongId(song.id);
      setSongPlaying(true);
      setSongPositionMs(safeOffset);
      setSongDurationMs(durationMs);

      song.notes.forEach((note) => {
        const noteStartMs = note.beat * beatMs;
        const noteLengthMs = Math.max(
          70,
          Math.min(note.duration * beatMs * 0.92, (note.beat + note.duration) * beatMs - noteStartMs),
        );
        const noteEndMs = noteStartMs + noteLengthMs;
        if (noteStartMs < safeOffset - 12) return;

        const onDelay = Math.max(0, (noteStartMs - safeOffset) / speed);
        const offDelay = Math.max(onDelay + 35, (noteEndMs - safeOffset) / speed);

        const onTimer = window.setTimeout(() => {
          if (songRunnerRef.current !== runner) return;
          incrementSongHeld(note.midi, note.velocity ?? 0.74);
          runner.openCounts.set(note.midi, (runner.openCounts.get(note.midi) ?? 0) + 1);
        }, onDelay);

        const offTimer = window.setTimeout(() => {
          if (songRunnerRef.current !== runner) return;
          const count = runner.openCounts.get(note.midi) ?? 0;
          if (count <= 1) {
            runner.openCounts.delete(note.midi);
          } else {
            runner.openCounts.set(note.midi, count - 1);
          }
          decrementSongHeld(note.midi);
        }, offDelay);

        runner.timers.push(onTimer, offTimer);
      });

      runner.progressTimer = window.setInterval(() => {
        if (songRunnerRef.current !== runner) return;
        const pos = clamp(
          runner.startOffsetMs + (performance.now() - runner.startedWallAt) * runner.speed,
          0,
          runner.durationMs,
        );
        songPositionRef.current = pos;
        setSongPositionMs(pos);
      }, 40);

      const remainingWallMs = Math.max(0, (durationMs - safeOffset) / speed);
      runner.endTimer = window.setTimeout(() => {
        if (songRunnerRef.current !== runner) return;
        if (songLoopRef.current) {
          scheduleSongFrom(song, 0, songSpeedRef.current);
        } else {
          stopSongPlayback();
        }
      }, remainingWallMs + 180);
    },
    [clearSongTimersAndNotes, decrementSongHeld, incrementSongHeld, stopSongPlayback],
  );

  const pauseSongPlayback = useCallback(() => {
    const runner = songRunnerRef.current;
    if (!runner) return;
    const pos = clamp(
      runner.startOffsetMs + (performance.now() - runner.startedWallAt) * runner.speed,
      0,
      runner.durationMs,
    );
    clearSongTimersAndNotes();
    songPlayingRef.current = false;
    songPositionRef.current = pos;
    setSongPlaying(false);
    setSongPositionMs(pos);
  }, [clearSongTimersAndNotes]);

  const stopRecording = useCallback(() => {
    if (!recordingRef.current) return;
    const wasArmed = recordingArmedRef.current;
    const durationMs = wasArmed
      ? 0
      : Math.max(1, Math.round(performance.now() - recordingStartRef.current));
    const events = [...recordingEventsRef.current];

    recordingOpenRef.current.forEach((_count, midi) => {
      events.push({ type: 'off', t: durationMs, midi });
    });
    (['sustain', 'sostenuto', 'soft'] as PedalType[]).forEach((pedal) => {
      if (!wasArmed && pedalStateRef.current[pedal]) {
        events.push({ type: pedal, t: durationMs, down: false });
      }
    });
    events.sort((a, b) => a.t - b.t);

    const noteCount = recordingNoteCountRef.current;
    recordingRef.current = false;
    recordingArmedRef.current = false;
    setIsRecording(false);
    setRecordingArmed(false);
    setRecordingElapsed(0);
    recordingEventsRef.current = [];
    recordingOpenRef.current = new Map();
    recordingNoteCountRef.current = 0;

    if (noteCount === 0) {
      showToast('还没有检测到音符，再试一次');
      return;
    }

    const nextNumber = takeCounterRef.current + 1;
    takeCounterRef.current = nextNumber;
    try {
      window.localStorage.setItem(TAKE_COUNTER_KEY, String(nextNumber));
    } catch {
      // Ignore storage write errors.
    }

    const take: Take = {
      id: `take-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
      name: `即兴 ${String(nextNumber).padStart(2, '0')}`,
      createdAt: Date.now(),
      durationMs,
      noteCount,
      events,
    };

    const reachedCap = takesRef.current.length >= MAX_TAKES;
    setTakes((current) => [take, ...current].slice(0, MAX_TAKES));
    showToast(
      reachedCap
        ? `已保存「${take.name}」（已达 ${MAX_TAKES} 条上限，已替换最早一条）`
        : `已保存「${take.name}」`,
    );
  }, [showToast]);

  const startRecording = useCallback(() => {
    if (recordingRef.current) return;
    stopSongPlayback();
    stopTakePlayback();
    recordingStartRef.current = 0;
    recordingEventsRef.current = [];
    recordingOpenRef.current = new Map();
    recordingNoteCountRef.current = 0;
    recordingRef.current = true;
    recordingArmedRef.current = true;
    setIsRecording(true);
    setRecordingArmed(true);
    setRecordingElapsed(0);
  }, [stopSongPlayback, stopTakePlayback]);

  const playOrToggleSong = useCallback(
    (song: Song) => {
      if (activeSongRef.current === song.id) {
        if (songPlayingRef.current) {
          pauseSongPlayback();
        } else {
          scheduleSongFrom(song, songPositionRef.current, songSpeedRef.current);
        }
        return;
      }
      if (recordingRef.current) stopRecording();
      stopTakePlayback();

      // Center piano viewport around opening notes of the song
      const openingNotes = song.notes.slice(0, 12).map((n) => midiToWhiteIndex(n.midi));
      if (openingNotes.length > 0) {
        const minW = Math.min(...openingNotes);
        const maxW = Math.max(...openingNotes);
        const centerW = (minW + maxW) / 2;
        const curCount = viewportRef.current.visibleWhiteCount;
        const maxStart = Math.max(0, TOTAL_WHITE_KEYS - curCount);
        setStartWhiteIndex(clamp(Math.round(centerW - curCount / 2), 0, maxStart));
      }

      scheduleSongFrom(song, 0, songSpeedRef.current);
    },
    [pauseSongPlayback, scheduleSongFrom, stopRecording, stopTakePlayback],
  );

  const handleSeekSong = useCallback(
    (ratio: number) => {
      const song = SONGS.find((s) => s.id === activeSongRef.current);
      if (!song) return;
      const durationMs = (song.totalBeats * 60_000) / song.bpm;
      const nextPos = clamp(ratio, 0, 1) * durationMs;
      if (songPlayingRef.current) {
        scheduleSongFrom(song, nextPos, songSpeedRef.current);
      } else {
        songPositionRef.current = nextPos;
        setSongPositionMs(nextPos);
      }
    },
    [scheduleSongFrom],
  );

  const handleSongSpeedChange = useCallback(
    (nextSpeed: number) => {
      setSongSpeed(nextSpeed);
      songSpeedRef.current = nextSpeed;
      const song = SONGS.find((s) => s.id === activeSongRef.current);
      if (song && songPlayingRef.current) {
        const runner = songRunnerRef.current;
        const currentPos = runner
          ? clamp(
              runner.startOffsetMs + (performance.now() - runner.startedWallAt) * runner.speed,
              0,
              runner.durationMs,
            )
          : songPositionRef.current;
        scheduleSongFrom(song, currentPos, nextSpeed);
      }
    },
    [scheduleSongFrom],
  );

  const scheduleTakeFrom = useCallback(
    (take: Take, startOffsetMs: number) => {
      clearTakeTimersAndNotes();
      const safeOffset = clamp(startOffsetMs, 0, take.durationMs);
      const startedWallAt = performance.now();

      const runner: TakePlaybackRunner = {
        take,
        timers: [],
        endTimer: 0,
        progressTimer: 0,
        openCounts: new Map(),
        startedWallAt,
        startOffsetMs: safeOffset,
        durationMs: take.durationMs,
      };
      takeRunnerRef.current = runner;
      playingTakeRef.current = take.id;
      takePlayingRef.current = true;
      takePositionRef.current = safeOffset;
      setPlayingTakeId(take.id);
      setTakePlaying(true);
      setTakePositionMs(safeOffset);
      setTakeDurationMs(take.durationMs);

      const sorted = [...take.events].sort((a, b) => a.t - b.t);

      // Reconstruct initial pedal states up to safeOffset
      const initialPedals: Record<PedalType, boolean> = {
        sustain: false,
        sostenuto: false,
        soft: false,
      };
      sorted.forEach((event) => {
        if (event.t <= safeOffset) {
          if (event.type === 'sustain' || event.type === 'sostenuto' || event.type === 'soft') {
            initialPedals[event.type] = event.down;
          }
        }
      });
      applyPedal('sustain', 'take', initialPedals.sustain);
      applyPedal('sostenuto', 'take', initialPedals.sostenuto);
      applyPedal('soft', 'take', initialPedals.soft);

      sorted.forEach((event) => {
        if (event.t < safeOffset) return;
        const delay = Math.max(0, event.t - safeOffset);
        const timer = window.setTimeout(() => {
          if (takeRunnerRef.current !== runner) return;
          if (event.type === 'on') {
            incrementSongHeld(event.midi, event.velocity);
            runner.openCounts.set(event.midi, (runner.openCounts.get(event.midi) ?? 0) + 1);
          } else if (event.type === 'off') {
            const count = runner.openCounts.get(event.midi) ?? 0;
            if (count > 0) {
              if (count === 1) {
                runner.openCounts.delete(event.midi);
              } else {
                runner.openCounts.set(event.midi, count - 1);
              }
              decrementSongHeld(event.midi);
            }
          } else if (
            event.type === 'sustain' ||
            event.type === 'sostenuto' ||
            event.type === 'soft'
          ) {
            applyPedal(event.type, 'take', event.down);
          }
        }, delay);
        runner.timers.push(timer);
      });

      runner.progressTimer = window.setInterval(() => {
        if (takeRunnerRef.current !== runner) return;
        const pos = clamp(
          runner.startOffsetMs + (performance.now() - runner.startedWallAt),
          0,
          runner.durationMs,
        );
        takePositionRef.current = pos;
        setTakePositionMs(pos);
      }, 40);

      runner.endTimer = window.setTimeout(() => {
        if (takeRunnerRef.current !== runner) return;
        stopTakePlayback();
      }, Math.max(0, take.durationMs - safeOffset) + 220);
    },
    [applyPedal, clearTakeTimersAndNotes, decrementSongHeld, incrementSongHeld, stopTakePlayback],
  );

  const pauseTakePlayback = useCallback(() => {
    const runner = takeRunnerRef.current;
    if (!runner) return;
    const pos = clamp(
      runner.startOffsetMs + (performance.now() - runner.startedWallAt),
      0,
      runner.durationMs,
    );
    clearTakeTimersAndNotes();
    takePlayingRef.current = false;
    takePositionRef.current = pos;
    setTakePlaying(false);
    setTakePositionMs(pos);
  }, [clearTakeTimersAndNotes]);

  const playOrToggleTake = useCallback(
    (take: Take) => {
      if (playingTakeRef.current === take.id) {
        if (takePlayingRef.current) {
          pauseTakePlayback();
        } else {
          scheduleTakeFrom(take, takePositionRef.current);
        }
        return;
      }
      if (recordingRef.current) stopRecording();
      stopSongPlayback();
      scheduleTakeFrom(take, 0);
    },
    [pauseTakePlayback, scheduleTakeFrom, stopRecording, stopSongPlayback],
  );

  const handleSeekTake = useCallback(
    (ratio: number) => {
      const take = takesRef.current.find((t) => t.id === playingTakeRef.current);
      if (!take) return;
      const nextPos = clamp(ratio, 0, 1) * take.durationMs;
      if (takePlayingRef.current) {
        scheduleTakeFrom(take, nextPos);
      } else {
        takePositionRef.current = nextPos;
        setTakePositionMs(nextPos);
      }
    },
    [scheduleTakeFrom],
  );

  const inputNoteOn = useCallback(
    (midi: number, velocity: number) => {
      // Play-along enabled: do NOT kill song or take playback when user presses a key!
      incrementUserHeld(midi, velocity);
      if (recordingRef.current) {
        const now = performance.now();
        if (recordingArmedRef.current) {
          recordingArmedRef.current = false;
          setRecordingArmed(false);
          recordingStartRef.current = now;
          (['sustain', 'sostenuto', 'soft'] as PedalType[]).forEach((pedal) => {
            if (pedalStateRef.current[pedal]) {
              recordingEventsRef.current.push({ type: pedal, t: 0, down: true });
            }
          });
        }
        recordingEventsRef.current.push({
          type: 'on',
          t: Math.max(0, now - recordingStartRef.current),
          midi,
          velocity,
        });
        const openCount = recordingOpenRef.current.get(midi) ?? 0;
        recordingOpenRef.current.set(midi, openCount + 1);
        recordingNoteCountRef.current += 1;
      }
    },
    [incrementUserHeld],
  );

  const inputNoteOff = useCallback(
    (midi: number) => {
      if (recordingRef.current && !recordingArmedRef.current) {
        const openCount = recordingOpenRef.current.get(midi) ?? 0;
        if (openCount > 0) {
          if (openCount === 1) {
            recordingOpenRef.current.delete(midi);
            recordingEventsRef.current.push({
              type: 'off',
              t: Math.max(0, performance.now() - recordingStartRef.current),
              midi,
            });
          } else {
            recordingOpenRef.current.set(midi, openCount - 1);
          }
        }
      }
      decrementUserHeld(midi);
    },
    [decrementUserHeld],
  );

  const toggleRecording = useCallback(() => {
    if (recordingRef.current) {
      stopRecording();
    } else {
      startRecording();
    }
  }, [startRecording, stopRecording]);

  const exportTake = useCallback(
    (take: Take) => {
      try {
        downloadMidi(take);
        showToast(`已导出「${take.name}.mid」`);
      } catch {
        showToast('MIDI 导出失败，请重试');
      }
    },
    [showToast],
  );

  const renameTake = useCallback(
    (takeId: string, nextName: string) => {
      setTakes((current) =>
        current.map((take) => (take.id === takeId ? { ...take, name: nextName } : take)),
      );
      showToast(`已重命名为「${nextName}」`);
    },
    [showToast],
  );

  const deleteTake = useCallback(
    (take: Take) => {
      if (playingTakeRef.current === take.id) stopTakePlayback();
      const originalIndex = takesRef.current.findIndex((item) => item.id === take.id);
      setTakes((current) => current.filter((item) => item.id !== take.id));
      showToast(`已删除「${take.name}」`, {
        undoLabel: '撤销',
        durationMs: 5_200,
        onUndo: () => {
          setTakes((current) => {
            if (current.some((item) => item.id === take.id)) return current;
            const copy = [...current];
            const insertAt = clamp(originalIndex, 0, copy.length);
            copy.splice(insertAt, 0, take);
            return copy.slice(0, MAX_TAKES);
          });
          setToast(null);
        },
      });
    },
    [showToast, stopTakePlayback],
  );

  const panicAll = useCallback(() => {
    stopSongPlayback();
    stopTakePlayback();
    keyboardHeldRef.current.clear();
    heldShiftsRef.current.clear();
    userHeldCountsRef.current.clear();
    songHeldCountsRef.current.clear();
    setUserHeldNotes(new Set());
    setSongHeldNotes(new Set());
    (['soft', 'sostenuto', 'sustain'] as PedalType[]).forEach((pedal) => {
      pedalSourcesRef.current[pedal].clear();
    });
    pedalStateRef.current = { soft: false, sostenuto: false, sustain: false };
    setPedalState({ soft: false, sostenuto: false, sustain: false });
    setPedalLatched({ soft: false, sostenuto: false, sustain: false });
    engine.panic();
    showToast('已停止全部发声');
  }, [engine, showToast, stopSongPlayback, stopTakePlayback]);

  const changeOctaveShift = useCallback(
    (delta: number) => {
      const currentShift = octaveShiftRef.current;
      const nextShift = clamp(currentShift + delta, MIN_OCTAVE_SHIFT, MAX_OCTAVE_SHIFT);
      if (nextShift === currentShift) {
        showToast(delta > 0 ? '已到键盘最高八度' : '已到键盘最低八度');
        return;
      }
      const nextBase = KEYBOARD_BASE_MIDI + nextShift * 12;
      const mappedTop = nextBase + 33;
      setOctaveShift(nextShift);
      octaveShiftRef.current = nextShift;

      const baseW = midiToWhiteIndex(nextBase);
      const topW = midiToWhiteIndex(mappedTop);
      const curCount = viewportRef.current.visibleWhiteCount;
      const maxStart = Math.max(0, TOTAL_WHITE_KEYS - curCount);
      setStartWhiteIndex((prev) => {
        if (baseW < prev) return clamp(baseW, 0, maxStart);
        if (topW >= prev + curCount) return clamp(topW - curCount + 1, 0, maxStart);
        return prev;
      });
      showToast(`键位音域：${midiToName(nextBase)} – ${midiToName(mappedTop)}`);
    },
    [showToast],
  );

  const toggleMetronomeWithToast = useCallback(() => {
    setMetronomeOn((current) => {
      const next = !current;
      showToast(next ? `节拍器已开启 · ${metroBpmRef.current} BPM` : '节拍器已暂停');
      return next;
    });
  }, [showToast]);

  useEffect(() => {
    engine.onProgress = setAudioProgress;
    engine.onSustainedChange = setSustainedNotes;
    engine.init();
    return () => {
      engine.onProgress = undefined;
      engine.onSustainedChange = undefined;
      void engine.close();
    };
  }, [engine]);

  useEffect(() => {
    engine.setProfile(profile);
  }, [engine, profile]);

  useEffect(() => {
    engine.setVolume(volume / 100);
  }, [engine, volume]);

  // Sound menu outside click & Escape / arrow-key navigation
  useEffect(() => {
    if (!soundMenuOpen) return undefined;
    const closeMenu = (event: PointerEvent) => {
      if (!soundMenuRef.current?.contains(event.target as Node)) {
        setSoundMenuOpen(false);
      }
    };
    const handleMenuKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        event.preventDefault();
        setSoundMenuOpen(false);
        soundTriggerRef.current?.focus();
        return;
      }
      const items = Array.from(
        soundMenuRef.current?.querySelectorAll<HTMLButtonElement>('[role="menuitemradio"]') ?? [],
      );
      if (items.length === 0) return;
      const currentIdx = items.indexOf(document.activeElement as HTMLButtonElement);
      if (event.key === 'ArrowDown') {
        event.preventDefault();
        items[(currentIdx + 1) % items.length]?.focus();
      } else if (event.key === 'ArrowUp') {
        event.preventDefault();
        items[(currentIdx - 1 + items.length) % items.length]?.focus();
      } else if (event.key === 'Home') {
        event.preventDefault();
        items[0]?.focus();
      } else if (event.key === 'End') {
        event.preventDefault();
        items[items.length - 1]?.focus();
      }
    };
    document.addEventListener('pointerdown', closeMenu);
    window.addEventListener('keydown', handleMenuKeyDown);
    return () => {
      document.removeEventListener('pointerdown', closeMenu);
      window.removeEventListener('keydown', handleMenuKeyDown);
    };
  }, [soundMenuOpen]);

  // Dynamic nav active state on scroll
  useEffect(() => {
    const updateActiveNav = () => {
      const songbookEl = document.getElementById('songbook');
      const toolsEl = document.getElementById('practice-tools');
      const scrollY = window.scrollY;
      if (songbookEl && songbookEl.getBoundingClientRect().top <= 160) {
        setActiveNav('songbook');
      } else if (toolsEl && toolsEl.getBoundingClientRect().top <= 160 && scrollY > 120) {
        setActiveNav('tools');
      } else {
        setActiveNav('stage');
      }
    };
    window.addEventListener('scroll', updateActiveNav, { passive: true });
    updateActiveNav();
    return () => window.removeEventListener('scroll', updateActiveNav);
  }, []);

  useEffect(() => {
    if (!modal) return undefined;
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => {
      document.body.style.overflow = previousOverflow;
    };
  }, [modal]);

  useEffect(() => {
    if (!modal) return;
    keyboardHeldRef.current.forEach((midi) => inputNoteOff(midi));
    keyboardHeldRef.current.clear();
    heldShiftsRef.current.clear();
    applyPedal('sustain', 'keyboard', false);
    applyPedal('soft', 'keyboard', false);
  }, [applyPedal, inputNoteOff, modal]);

  useEffect(() => {
    if (!isRecording || recordingArmed) return undefined;
    const timer = window.setInterval(() => {
      setRecordingElapsed(performance.now() - recordingStartRef.current);
    }, 50);
    return () => window.clearInterval(timer);
  }, [isRecording, recordingArmed]);

  useEffect(() => {
    try {
      window.localStorage.setItem(TAKES_STORAGE_KEY, JSON.stringify(takes));
    } catch {
      // Private browsing and full storage should never interrupt performance.
    }
  }, [takes]);

  useEffect(
    () => () => {
      if (toastTimerRef.current) window.clearTimeout(toastTimerRef.current);
      clearSongTimersAndNotes();
      clearTakeTimersAndNotes();
    },
    [clearSongTimersAndNotes, clearTakeTimersAndNotes],
  );

  useEffect(() => {
    if (modal) return undefined;

    const keyMap = buildKeyMap(octaveShift);
    const handleKeyDown = (event: KeyboardEvent) => {
      if (soundMenuOpenRef.current) return;

      const target = event.target as HTMLElement | null;
      const isRangeInput =
        target?.tagName === 'INPUT' && (target as HTMLInputElement).type === 'range';
      const isEditableInput =
        target?.tagName === 'INPUT' &&
        !['range', 'checkbox', 'radio', 'button'].includes((target as HTMLInputElement).type);

      if (
        target &&
        (isEditableInput ||
          target.tagName === 'TEXTAREA' ||
          target.tagName === 'SELECT' ||
          target.isContentEditable)
      ) {
        return;
      }

      // Do NOT intercept navigation keys when focus is on a range slider or minimap slider
      if (
        (isRangeInput || target?.getAttribute('role') === 'slider') &&
        ['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown', 'Home', 'End', 'PageUp', 'PageDown'].includes(
          event.code,
        )
      ) {
        return;
      }

      // Bypass global piano/Space shortcuts when a button has keyboard :focus-visible
      const isButtonFocusVisible =
        target?.tagName === 'BUTTON' &&
        typeof target.matches === 'function' &&
        target.matches(':focus-visible');
      if (isButtonFocusVisible && (event.code === 'Space' || event.code === 'Enter')) {
        return;
      }

      if (event.isComposing) return;

      // Alt+M toggles metronome; Alt+S toggles sostenuto latch
      if (event.altKey && !event.metaKey && !event.ctrlKey) {
        if (event.code === 'KeyM') {
          event.preventDefault();
          if (!event.repeat) toggleMetronomeWithToast();
          return;
        }
        if (event.code === 'KeyS') {
          event.preventDefault();
          if (!event.repeat) {
            const willLatch = !pedalSourcesRef.current.sostenuto.has('latch');
            togglePedalLatch('sostenuto');
            showToast(willLatch ? '选择延音踏板已锁存' : '选择延音踏板已释放');
          }
          return;
        }
        return;
      }

      if (event.metaKey || event.ctrlKey) return;

      if (event.code === 'Backquote') {
        event.preventDefault();
        if (!event.repeat) toggleMetronomeWithToast();
        return;
      }

      if (event.code === 'Space') {
        event.preventDefault();
        if (!event.repeat) applyPedal('sustain', 'keyboard', true);
        return;
      }

      if (event.code === 'ShiftLeft' || event.code === 'ShiftRight') {
        heldShiftsRef.current.add(event.code);
        applyPedal('soft', 'keyboard', true);
        return;
      }

      if (event.code === 'ArrowLeft' || event.code === 'ArrowRight') {
        event.preventDefault();
        if (!event.repeat) {
          changeOctaveShift(event.code === 'ArrowLeft' ? -1 : 1);
        }
        return;
      }

      const binding = keyMap.get(event.code);
      if (!binding) return;
      event.preventDefault();
      if (event.repeat || keyboardHeldRef.current.has(event.code)) return;
      keyboardHeldRef.current.set(event.code, binding.midi);
      const humanVelocity = clamp(
        (baseVelocity / 100) * (0.95 + Math.random() * 0.1),
        0.15,
        1,
      );
      inputNoteOn(binding.midi, humanVelocity);
    };

    const handleKeyUp = (event: KeyboardEvent) => {
      if (event.code === 'Space') {
        applyPedal('sustain', 'keyboard', false);
        return;
      }
      if (event.code === 'ShiftLeft' || event.code === 'ShiftRight') {
        heldShiftsRef.current.delete(event.code);
        if (heldShiftsRef.current.size === 0) {
          applyPedal('soft', 'keyboard', false);
        }
        return;
      }
      const midi = keyboardHeldRef.current.get(event.code);
      if (midi === undefined) return;
      keyboardHeldRef.current.delete(event.code);
      inputNoteOff(midi);
    };

    const releaseKeyboard = () => {
      keyboardHeldRef.current.forEach((midi) => inputNoteOff(midi));
      keyboardHeldRef.current.clear();
      heldShiftsRef.current.clear();
      applyPedal('sustain', 'keyboard', false);
      applyPedal('soft', 'keyboard', false);
    };

    window.addEventListener('keydown', handleKeyDown);
    window.addEventListener('keyup', handleKeyUp);
    window.addEventListener('blur', releaseKeyboard);
    return () => {
      window.removeEventListener('keydown', handleKeyDown);
      window.removeEventListener('keyup', handleKeyUp);
      window.removeEventListener('blur', releaseKeyboard);
    };
  }, [
    applyPedal,
    baseVelocity,
    changeOctaveShift,
    inputNoteOff,
    inputNoteOn,
    modal,
    octaveShift,
    showToast,
    toggleMetronomeWithToast,
    togglePedalLatch,
  ]);

  const keyMap = useMemo(() => buildKeyMap(octaveShift), [octaveShift]);

  const allActiveNotes = useMemo(() => {
    const merged = new Set<number>();
    userHeldNotes.forEach((m) => merged.add(m));
    songHeldNotes.forEach((m) => merged.add(m));
    return [...merged].sort((a, b) => a - b);
  }, [userHeldNotes, songHeldNotes]);

  const activeSolfege = getNoteTimbre(allActiveNotes);
  const activeNoteNames = allActiveNotes.map(midiToName).join(' · ');
  const mappedBaseMidi = KEYBOARD_BASE_MIDI + octaveShift * 12;
  const mappedRangeLabel = `${midiToName(mappedBaseMidi)} – ${midiToName(mappedBaseMidi + 33)}`;
  const selectedProfile = SOUND_PROFILES.find((item) => item.id === profile) ?? SOUND_PROFILES[0];
  const sampleLabel =
    audioProgress.phase === 'loading'
      ? `加载音源 ${audioProgress.loaded}/${audioProgress.total}`
      : audioProgress.phase === 'ready'
        ? 'Salamander 采样就绪'
        : '合成音源就绪';
  const sampleShortLabel =
    audioProgress.phase === 'loading'
      ? `${audioProgress.loaded}/${audioProgress.total}`
      : audioProgress.phase === 'ready'
        ? '采样'
        : '合成';

  const currentNav: NavSection = modal === 'recordings' ? 'recordings' : activeNav;

  const scrollToTop = () => window.scrollTo({ top: 0, behavior: 'smooth' });
  const scrollToTools = () =>
    document.getElementById('practice-tools')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
  const scrollToSongbook = () =>
    document.getElementById('songbook')?.scrollIntoView({ behavior: 'smooth', block: 'start' });

  return (
    <div
      className="app"
      onPointerDownCapture={() => {
        try {
          engine.startContext();
        } catch {
          // The engine will surface fallback state through loading progress.
        }
      }}
    >
      <header className="app-header">
        <button
          type="button"
          className="brand"
          onClick={(event) => {
            scrollToTop();
            if (event.detail > 0) event.currentTarget.blur();
          }}
          aria-label="回到演奏台"
        >
          <span className="brand-mark" aria-hidden="true">
            <i />
            <i />
            <i />
            <i />
            <i />
          </span>
          <span className="brand-copy">
            <strong>NOCTURNE</strong>
            <small>夜曲钢琴</small>
          </span>
        </button>

        <nav className="main-nav" aria-label="主导航">
          <button
            type="button"
            className={currentNav === 'stage' ? 'is-active' : ''}
            aria-current={currentNav === 'stage' ? 'page' : undefined}
            onClick={(event) => {
              scrollToTop();
              if (event.detail > 0) event.currentTarget.blur();
            }}
          >
            {currentNav === 'stage' && <span className="nav-dot" />}
            演奏台
          </button>
          <button
            type="button"
            className={currentNav === 'tools' ? 'is-active' : ''}
            aria-current={currentNav === 'tools' ? 'page' : undefined}
            onClick={(event) => {
              scrollToTools();
              if (event.detail > 0) event.currentTarget.blur();
            }}
          >
            <SlidersHorizontal size={14} />
            节拍与录音
          </button>
          <button
            type="button"
            className={currentNav === 'songbook' ? 'is-active' : ''}
            aria-current={currentNav === 'songbook' ? 'page' : undefined}
            onClick={(event) => {
              scrollToSongbook();
              if (event.detail > 0) event.currentTarget.blur();
            }}
          >
            <BookOpen size={14} />
            练习曲
          </button>
          <button
            type="button"
            className={currentNav === 'recordings' ? 'is-active' : ''}
            onClick={(event) => {
              setModal('recordings');
              if (event.detail > 0) event.currentTarget.blur();
            }}
          >
            <ListMusic size={14} />
            录音{takes.length > 0 ? ` (${takes.length})` : ''}
          </button>
        </nav>

        <div className="header-actions">
          <div className="sound-menu-wrap" ref={soundMenuRef}>
            <button
              ref={soundTriggerRef}
              type="button"
              className={`sound-trigger${soundMenuOpen ? ' is-open' : ''}`}
              aria-haspopup="menu"
              aria-expanded={soundMenuOpen}
              aria-label={`音色空间：${selectedProfile.name}`}
              title={`音色空间：${selectedProfile.name}`}
              onClick={() => setSoundMenuOpen((open) => !open)}
            >
              <Headphones size={16} />
              <span>
                <small>音色空间</small>
                <strong>{selectedProfile.name}</strong>
              </span>
              <ChevronDown size={14} className="chevron" />
            </button>
            {soundMenuOpen && (
              <div className="sound-menu" role="menu" aria-label="音色空间与音量设置">
                <span className="sound-menu-label">选择声场</span>
                {SOUND_PROFILES.map((item) => (
                  <button
                    key={item.id}
                    type="button"
                    role="menuitemradio"
                    aria-checked={item.id === profile}
                    className={item.id === profile ? 'is-selected' : ''}
                    onClick={() => {
                      setProfile(item.id);
                      setSoundMenuOpen(false);
                      soundTriggerRef.current?.focus();
                    }}
                  >
                    <span className="sound-option-copy">
                      <strong>{item.name}</strong>
                      <small>{item.description}</small>
                    </span>
                    {item.id === profile && <Check size={15} />}
                  </button>
                ))}

                <div className="sound-menu-volume">
                  <div className="sound-menu-volume-head">
                    <span className="sound-menu-label">主音量</span>
                    <strong>{volume}%</strong>
                  </div>
                  <div className="sound-menu-volume-row">
                    <Volume2 size={15} aria-hidden="true" />
                    <input
                      type="range"
                      min={0}
                      max={100}
                      value={volume}
                      aria-label="主音量"
                      style={{ ['--range-progress' as string]: `${volume}%` }}
                      onChange={(event) => setVolume(Number(event.target.value))}
                      onPointerUp={(event) => event.currentTarget.blur()}
                    />
                  </div>
                </div>
              </div>
            )}
          </div>

          <label className="volume-control">
            <Volume2 size={16} aria-hidden="true" />
            <input
              type="range"
              min={0}
              max={100}
              value={volume}
              aria-label="主音量"
              style={{ ['--range-progress' as string]: `${volume}%` }}
              onChange={(event) => setVolume(Number(event.target.value))}
              onPointerUp={(event) => event.currentTarget.blur()}
            />
            <span>{volume}</span>
          </label>

          <button
            type="button"
            className="mobile-recordings-btn"
            aria-label={`打开录音手记（共 ${takes.length} 条）`}
            title="录音手记"
            onClick={(event) => {
              setModal('recordings');
              if (event.detail > 0) event.currentTarget.blur();
            }}
          >
            <ListMusic size={16} />
            {takes.length > 0 && <span className="mobile-badge">{takes.length}</span>}
          </button>

          <button
            type="button"
            className="guide-button"
            aria-label="打开电脑键位图"
            title="查看电脑键盘演奏键位图"
            onClick={(event) => {
              setModal('keys');
              if (event.detail > 0) event.currentTarget.blur();
            }}
          >
            <Keyboard size={16} />
            <span>键位</span>
          </button>
        </div>
      </header>

      <main className="workspace">
        <section className="performance-column" aria-label="演奏台">
          <div className="stage-strip">
            <div className={`now-playing-strip${allActiveNotes.length > 0 ? ' is-active' : ''}`}>
              <div className="listen-bars" aria-hidden="true">
                {[7, 14, 20, 11, 17].map((height, index) => (
                  <span
                    key={index}
                    style={{ height: `${height}px`, animationDelay: `${index * -0.12}s` }}
                  />
                ))}
              </div>
              <div className="now-playing-inline">
                <strong className="now-playing-solfege">
                  {activeSolfege || '中央 C 就绪'}
                </strong>
                <span className="now-playing-notes">
                  {activeNoteNames || '点击琴键或使用键盘开始演奏'}
                </span>
              </div>
            </div>

            <div className="stage-strip-tools">
              <div
                className="segmented-control label-mode-control"
                role="group"
                aria-label="琴键音名标注模式"
              >
                {LABEL_MODE_OPTIONS.map((option) => (
                  <button
                    key={option.id}
                    type="button"
                    className={labelMode === option.id ? 'is-selected' : ''}
                    aria-pressed={labelMode === option.id}
                    onClick={(event) => {
                      setLabelMode(option.id);
                      if (event.detail > 0) event.currentTarget.blur();
                    }}
                  >
                    {option.label}
                  </button>
                ))}
              </div>

              <button
                type="button"
                className={`strip-chip desktop-only-hint${showKeyHints ? ' is-selected' : ''}`}
                aria-pressed={showKeyHints}
                title="显示或隐藏琴键上的电脑键位提示"
                onClick={(event) => {
                  setShowKeyHints((v) => !v);
                  if (event.detail > 0) event.currentTarget.blur();
                }}
              >
                键位标
              </button>

              <button
                type="button"
                className="strip-chip panic-button"
                aria-label="停止全部声音"
                title="停止全部声音（Panic）"
                onClick={(event) => {
                  panicAll();
                  if (event.detail > 0) event.currentTarget.blur();
                }}
              >
                <VolumeX size={14} />
                <span>静音</span>
              </button>

              <span
                className={`sample-status-pill is-${audioProgress.phase}`}
                title={sampleLabel}
                aria-live="polite"
              >
                <span className="sample-led" aria-hidden="true" />
                <span className="sample-label-full">{sampleLabel}</span>
                <span className="sample-label-short">{sampleShortLabel}</span>
              </span>
            </div>
          </div>

          <Piano
            startWhiteIndex={startWhiteIndex}
            visibleWhiteCount={visibleWhiteCount}
            onViewportChange={handleViewportChange}
            userHeldNotes={userHeldNotes}
            songHeldNotes={songHeldNotes}
            sustainedNotes={sustainedNotes}
            keyMap={keyMap}
            baseVelocity={baseVelocity / 100}
            sustainOn={pedalState.sustain}
            softOn={pedalState.soft}
            sostenutoOn={pedalState.sostenuto}
            sustainLatched={pedalLatched.sustain}
            softLatched={pedalLatched.soft}
            sostenutoLatched={pedalLatched.sostenuto}
            labelMode={labelMode}
            showKeyHints={showKeyHints}
            onNoteOn={inputNoteOn}
            onNoteOff={inputNoteOff}
            onTogglePedalLatch={togglePedalLatch}
          />

          <div className="control-deck glass-card">
            <div className="deck-controls">
              <div className="deck-group octave-group">
                <span className="deck-label">电脑键盘八度</span>
                <div className="octave-stepper">
                  <button
                    type="button"
                    aria-label="键盘降低一个八度"
                    onClick={(event) => {
                      changeOctaveShift(-1);
                      if (event.detail > 0) event.currentTarget.blur();
                    }}
                    disabled={octaveShift <= MIN_OCTAVE_SHIFT}
                  >
                    <ChevronLeft size={16} />
                  </button>
                  <div>
                    <strong>{mappedRangeLabel}</strong>
                    <small>映射音域</small>
                  </div>
                  <button
                    type="button"
                    aria-label="键盘升高一个八度"
                    onClick={(event) => {
                      changeOctaveShift(1);
                      if (event.detail > 0) event.currentTarget.blur();
                    }}
                    disabled={octaveShift >= MAX_OCTAVE_SHIFT}
                  >
                    <ChevronRight size={16} />
                  </button>
                </div>
              </div>

              <span className="deck-divider" />

              <div className="deck-group velocity-group">
                <div className="deck-label-row">
                  <span className="deck-label">触键力度</span>
                  <strong>{baseVelocity}%</strong>
                </div>
                <input
                  type="range"
                  className="tempo-slider velocity-slider"
                  min={35}
                  max={100}
                  value={baseVelocity}
                  aria-label="触键力度"
                  style={{
                    ['--range-progress' as string]: `${((baseVelocity - 35) / 65) * 100}%`,
                  }}
                  onChange={(event) => setBaseVelocity(Number(event.target.value))}
                  onPointerUp={(event) => event.currentTarget.blur()}
                />
              </div>

              <span className="deck-divider deck-hints-divider" />

              <div className="deck-hints" aria-label="演奏快捷键">
                <span>
                  <kbd>Space</kbd> 延音
                </span>
                <span>
                  <kbd>Shift</kbd> 柔音
                </span>
                <span>
                  <kbd>←</kbd>
                  <kbd>→</kbd> 八度
                </span>
                <span>
                  <kbd>`</kbd> 节拍器
                </span>
                <button
                  type="button"
                  onClick={(event) => {
                    setModal('keys');
                    if (event.detail > 0) event.currentTarget.blur();
                  }}
                >
                  完整键位图 <ChevronRight size={13} />
                </button>
              </div>
            </div>
          </div>

          <div className="tools-dock" id="practice-tools" aria-label="练习工具">
            <Metronome
              engine={engine}
              active={metronomeOn}
              bpm={metroBpm}
              onBpmChange={setMetroBpm}
              onActiveChange={setMetronomeOn}
            />
            <RecorderCard
              isRecording={isRecording}
              isArmed={recordingArmed}
              elapsedMs={recordingElapsed}
              takes={takes}
              playingTakeId={playingTakeId}
              takePlaying={takePlaying}
              takePositionMs={takePositionMs}
              takeDurationMs={takeDurationMs}
              onToggleRecording={toggleRecording}
              onPlayOrToggleTake={playOrToggleTake}
              onSeekTake={handleSeekTake}
              onExportTake={exportTake}
              onOpenLibrary={() => setModal('recordings')}
            />
          </div>

          <Songbook
            songs={SONGS}
            activeSongId={activeSongId}
            isPlaying={songPlaying}
            positionMs={songPositionMs}
            durationMs={songDurationMs}
            speed={songSpeed}
            loop={songLoop}
            onPlayOrToggleSong={playOrToggleSong}
            onStopSong={stopSongPlayback}
            onSeekSong={handleSeekSong}
            onSpeedChange={handleSongSpeedChange}
            onToggleLoop={() => setSongLoop((value) => !value)}
          />
        </section>
      </main>

      <footer className="app-footer">
        <span>NOCTURNE · 夜曲钢琴</span>
        <span>Salamander Grand Piano samples by Alexander Holm · CC BY 3.0</span>
        <span>为表达而作</span>
      </footer>

      {modal === 'keys' && (
        <KeyboardGuideModal octaveShift={octaveShift} onClose={() => setModal(null)} />
      )}
      {modal === 'recordings' && (
        <RecordingsModal
          takes={takes}
          maxTakes={MAX_TAKES}
          playingTakeId={playingTakeId}
          takePlaying={takePlaying}
          takePositionMs={takePositionMs}
          takeDurationMs={takeDurationMs}
          onClose={() => setModal(null)}
          onPlayOrToggleTake={playOrToggleTake}
          onSeekTake={handleSeekTake}
          onRenameTake={renameTake}
          onExportTake={exportTake}
          onDeleteTake={deleteTake}
        />
      )}

      {toast && (
        <div className="toast" role="status" aria-live="polite">
          <span className="toast-dot" aria-hidden="true" />
          <span className="toast-text">{toast.message}</span>
          {toast.onUndo && (
            <button
              type="button"
              className="toast-undo"
              onClick={() => toast.onUndo?.()}
            >
              {toast.undoLabel ?? '撤销'}
            </button>
          )}
        </div>
      )}

      {isRecording && (
        <button
          type="button"
          className="recording-indicator"
          aria-label={`停止录音，当前 ${recordingArmed ? '等待首个音符' : formatClock(recordingElapsed)}`}
          onClick={stopRecording}
        >
          <span className="rec-pulse-dot" aria-hidden="true" />
          <span>{recordingArmed ? 'REC · 等待触键' : `REC · ${formatClock(recordingElapsed)}`}</span>
          <Square size={10} fill="currentColor" aria-hidden="true" />
        </button>
      )}
    </div>
  );
}
