import type { SongNote } from '../types';

const SHARP_NAMES = ['C', 'C♯', 'D', 'D♯', 'E', 'F', 'F♯', 'G', 'G♯', 'A', 'A♯', 'B'];
const SOLFEGE_NAMES = ['Do', 'Do♯', 'Re', 'Re♯', 'Mi', 'Fa', 'Fa♯', 'Sol', 'Sol♯', 'La', 'La♯', 'Si'];

export const PIANO_MIN_MIDI = 21; // A0
export const PIANO_MAX_MIDI = 108; // C8

export function midiToName(midi: number): string {
  const octave = Math.floor(midi / 12) - 1;
  return `${SHARP_NAMES[midi % 12]}${octave}`;
}

export function midiToSolfege(midi: number): string {
  return SOLFEGE_NAMES[midi % 12];
}

export function isBlackKey(midi: number): boolean {
  const pc = midi % 12;
  return pc === 1 || pc === 3 || pc === 6 || pc === 8 || pc === 10;
}

/**
 * Authentic acoustic grand piano black-key horizontal offset in white-key width units.
 * C#/F# shift slightly left, D#/A# shift slightly right, G# stays centered.
 */
export function getBlackKeyOffset(midi: number): number {
  switch (midi % 12) {
    case 1:
      return -0.055; // C#
    case 3:
      return 0.055; // D#
    case 6:
      return -0.06; // F#
    case 8:
      return 0; // G#
    case 10:
      return 0.06; // A#
    default:
      return 0;
  }
}

export interface PianoBlackKey {
  midi: number;
  boundary: number; // number of white keys strictly below this black key in the 88-key layout
  offset: number;
}

const allNotes = Array.from(
  { length: PIANO_MAX_MIDI - PIANO_MIN_MIDI + 1 },
  (_, index) => PIANO_MIN_MIDI + index,
);

export const ALL_88_WHITES: number[] = allNotes.filter((midi) => !isBlackKey(midi));
export const TOTAL_WHITE_KEYS = ALL_88_WHITES.length; // 52

export const ALL_88_BLACKS: PianoBlackKey[] = allNotes
  .filter((midi) => isBlackKey(midi))
  .map((midi) => ({
    midi,
    boundary: ALL_88_WHITES.filter((whiteMidi) => whiteMidi < midi).length,
    offset: getBlackKeyOffset(midi),
  }));

export function midiToWhiteIndex(midi: number): number {
  const clamped = clamp(midi, PIANO_MIN_MIDI, PIANO_MAX_MIDI);
  let whiteIdx = 0;
  for (let i = 0; i < ALL_88_WHITES.length; i += 1) {
    if (ALL_88_WHITES[i] <= clamped) {
      whiteIdx = i;
    } else {
      break;
    }
  }
  return whiteIdx;
}

export function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value));
}

export function formatClock(milliseconds: number): string {
  const totalTenths = Math.max(0, Math.floor(milliseconds / 100));
  const minutes = Math.floor(totalTenths / 600);
  const seconds = Math.floor((totalTenths % 600) / 10);
  const tenths = totalTenths % 10;
  return `${String(minutes).padStart(2, '0')}:${String(seconds).padStart(2, '0')}.${tenths}`;
}

export function formatShortClock(milliseconds: number): string {
  const totalSeconds = Math.max(0, Math.round(milliseconds / 1000));
  const minutes = Math.floor(totalSeconds / 60);
  const seconds = totalSeconds % 60;
  return `${String(minutes).padStart(2, '0')}:${String(seconds).padStart(2, '0')}`;
}

export function getNoteTimbre(notes: number[]): string {
  const unique = [...new Set(notes)].sort((a, b) => a - b);
  if (unique.length === 0) return '';
  return unique.map(midiToSolfege).join(' · ');
}

export function normalizeSongNotes(notes: SongNote[]): SongNote[] {
  return notes
    .map((note) => ({
      ...note,
      duration: Math.max(0.08, note.duration),
      velocity: note.velocity ?? 0.74,
    }))
    .sort((a, b) => a.beat - b.beat || a.midi - b.midi);
}
