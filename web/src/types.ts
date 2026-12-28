export type SoundProfileId = 'studio' | 'hall' | 'chamber';

export type MetronomeTone = 'wood' | 'electronic';

export type TimeSignature = '2/4' | '3/4' | '4/4' | '6/8';

export type KeyLabelMode = 'all' | 'c-only' | 'solfege' | 'clean';

export type PedalType = 'soft' | 'sostenuto' | 'sustain';

export interface SongNote {
  midi: number;
  beat: number;
  duration: number;
  velocity?: number;
}

export interface Song {
  id: string;
  title: string;
  subtitle: string;
  composer: string;
  era: string;
  difficulty: string;
  bpm: number;
  totalBeats: number;
  accent: 'amber' | 'sage' | 'rose' | 'blue';
  notes: SongNote[];
}

export type PerformanceEvent =
  | { type: 'on'; t: number; midi: number; velocity: number }
  | { type: 'off'; t: number; midi: number }
  | { type: 'sustain'; t: number; down: boolean }
  | { type: 'sostenuto'; t: number; down: boolean }
  | { type: 'soft'; t: number; down: boolean };

export interface Take {
  id: string;
  name: string;
  createdAt: number;
  durationMs: number;
  noteCount: number;
  events: PerformanceEvent[];
}

export interface AudioProgress {
  loaded: number;
  total: number;
  phase: 'loading' | 'ready' | 'fallback';
}
