import type { Take } from '../types';

const TICKS_PER_QUARTER = 480;
const TEMPO_MICROSECONDS = 500_000;
const TICKS_PER_MILLISECOND = (TICKS_PER_QUARTER * 1_000_000) / TEMPO_MICROSECONDS / 1000;

function variableLength(value: number): number[] {
  let remaining = Math.max(0, Math.round(value));
  const bytes = [remaining & 0x7f];
  remaining >>= 7;
  while (remaining > 0) {
    bytes.unshift((remaining & 0x7f) | 0x80);
    remaining >>= 7;
  }
  return bytes;
}

function textBytes(value: string): number[] {
  return Array.from(new TextEncoder().encode(value));
}

function trackChunk(events: number[]): number[] {
  return [
    0x4d, 0x54, 0x72, 0x6b,
    (events.length >>> 24) & 0xff,
    (events.length >>> 16) & 0xff,
    (events.length >>> 8) & 0xff,
    events.length & 0xff,
    ...events,
  ];
}

function metaEvent(type: number, payload: number[]): number[] {
  return [0xff, type, payload.length, ...payload];
}

export function buildMidiFile(take: Take): Uint8Array {
  const sortedEvents = [...take.events].sort((a, b) => a.t - b.t);
  const midiEvents: { tick: number; priority: number; bytes: number[] }[] = [];

  for (const event of sortedEvents) {
    const tick = Math.round(event.t * TICKS_PER_MILLISECOND);
    if (event.type === 'on') {
      midiEvents.push({
        tick,
        priority: 1,
        bytes: [0x90, Math.max(0, Math.min(127, event.midi)), Math.max(1, Math.min(127, Math.round(event.velocity * 127)))],
      });
    } else if (event.type === 'off') {
      midiEvents.push({
        tick,
        priority: 0,
        bytes: [0x80, Math.max(0, Math.min(127, event.midi)), 0],
      });
    } else if (event.type === 'sustain') {
      midiEvents.push({
        tick,
        priority: 0,
        bytes: [0xb0, 64, event.down ? 127 : 0],
      });
    } else if (event.type === 'sostenuto') {
      midiEvents.push({
        tick,
        priority: 0,
        bytes: [0xb0, 66, event.down ? 127 : 0],
      });
    } else if (event.type === 'soft') {
      midiEvents.push({
        tick,
        priority: 0,
        bytes: [0xb0, 67, event.down ? 127 : 0],
      });
    }
  }

  midiEvents.sort((a, b) => a.tick - b.tick || a.priority - b.priority);

  const track: number[] = [];
  track.push(...variableLength(0), ...metaEvent(0x03, textBytes(take.name)));
  track.push(...variableLength(0), ...metaEvent(0x51, [0x07, 0xa1, 0x20]));
  track.push(...variableLength(0), ...metaEvent(0x58, [0x04, 0x02, 0x18, 0x08]));
  track.push(...variableLength(0), ...metaEvent(0x59, [0x00, 0x00]));

  let previousTick = 0;
  for (const event of midiEvents) {
    const delta = Math.max(0, event.tick - previousTick);
    track.push(...variableLength(delta), ...event.bytes);
    previousTick = event.tick;
  }
  track.push(...variableLength(Math.max(0, Math.round(take.durationMs * TICKS_PER_MILLISECOND) - previousTick)));
  track.push(...metaEvent(0x2f, []));

  const trackData = trackChunk(track);
  const header = [
    0x4d, 0x54, 0x68, 0x64,
    0x00, 0x00, 0x00, 0x06,
    0x00, 0x00,
    0x00, 0x01,
    (TICKS_PER_QUARTER >>> 8) & 0xff,
    TICKS_PER_QUARTER & 0xff,
  ];

  return new Uint8Array([...header, ...trackData]);
}

export function downloadMidi(take: Take): void {
  const data = buildMidiFile(take);
  const blob = new Blob([data.buffer as ArrayBuffer], { type: 'audio/midi' });
  const url = URL.createObjectURL(blob);
  const anchor = document.createElement('a');
  anchor.href = url;
  anchor.download = `${take.name.replace(/\s+/g, '-').toLowerCase() || 'nocturne-take'}.mid`;
  document.body.appendChild(anchor);
  anchor.click();
  anchor.remove();
  window.setTimeout(() => URL.revokeObjectURL(url), 1_000);
}
