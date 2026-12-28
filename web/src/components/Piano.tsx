import { useCallback, useEffect, useMemo, useRef } from 'react';
import type { PhysicalBinding } from '../data/keyboardMap';
import {
  ALL_88_BLACKS,
  ALL_88_WHITES,
  clamp,
  midiToName,
  midiToSolfege,
  midiToWhiteIndex,
  TOTAL_WHITE_KEYS,
} from '../audio/music';
import type { KeyLabelMode, PedalType } from '../types';

interface PianoProps {
  startWhiteIndex: number;
  visibleWhiteCount: number;
  onViewportChange: (
    startWhiteIndex: number,
    visibleWhiteCount: number,
    isUserInteraction?: boolean,
  ) => void;
  userHeldNotes: Set<number>;
  songHeldNotes: Set<number>;
  sustainedNotes: Set<number>;
  keyMap: Map<string, PhysicalBinding & { midi: number }>;
  baseVelocity: number;
  sustainOn: boolean;
  softOn: boolean;
  sostenutoOn: boolean;
  sustainLatched: boolean;
  softLatched: boolean;
  sostenutoLatched: boolean;
  labelMode: KeyLabelMode;
  showKeyHints: boolean;
  onNoteOn: (midi: number, velocity: number) => void;
  onNoteOff: (midi: number) => void;
  onTogglePedalLatch: (pedal: PedalType) => void;
}

interface PointerNote {
  midi: number; // -1 if pointer dragged outside keys while still held
  velocity: number;
}

const BLACK_WIDTH_RATIO = 0.61;
const MINIMAP_BLACK_WIDTH = (100 / TOTAL_WHITE_KEYS) * 0.62;

const ZOOM_PRESETS = [
  { whites: 15, label: '2八度', shortLabel: '2' },
  { whites: 22, label: '3八度', shortLabel: '3' },
  { whites: 36, label: '5八度', shortLabel: '5' },
  { whites: 52, label: '88键', shortLabel: '88' },
];

function findKeyAtPoint(
  clientX: number,
  clientY: number,
): { midi: number; rect: DOMRect } | null {
  const el = document.elementFromPoint(clientX, clientY);
  const keyEl = el?.closest<HTMLElement>('[data-midi]');
  if (!keyEl) return null;
  const midi = Number(keyEl.dataset.midi);
  if (!Number.isFinite(midi)) return null;
  return { midi, rect: keyEl.getBoundingClientRect() };
}

export function Piano({
  startWhiteIndex,
  visibleWhiteCount,
  onViewportChange,
  userHeldNotes,
  songHeldNotes,
  sustainedNotes,
  keyMap,
  baseVelocity,
  sustainOn,
  softOn,
  sostenutoOn,
  sustainLatched,
  softLatched,
  sostenutoLatched,
  labelMode,
  showKeyHints,
  onNoteOn,
  onNoteOff,
  onTogglePedalLatch,
}: PianoProps) {
  const pointerNotes = useRef(new Map<number, PointerNote>());
  const callbacksRef = useRef({ onNoteOn, onNoteOff });
  callbacksRef.current = { onNoteOn, onNoteOff };

  const minimapTrackRef = useRef<HTMLDivElement>(null);
  const minimapDragRef = useRef<{
    pointerId: number;
    grabOffsetWhites: number;
  } | null>(null);

  const clampedCount = clamp(visibleWhiteCount, 12, TOTAL_WHITE_KEYS);
  const maxStart = Math.max(0, TOTAL_WHITE_KEYS - clampedCount);
  const clampedStart = clamp(startWhiteIndex, 0, maxStart);

  const layout = useMemo(() => {
    const whites = ALL_88_WHITES.slice(clampedStart, clampedStart + clampedCount);
    const blacks = ALL_88_BLACKS.filter(
      (black) => black.boundary > clampedStart && black.boundary < clampedStart + clampedCount,
    ).map((black) => ({
      ...black,
      localBoundary: black.boundary - clampedStart,
    }));
    const startMidi = whites[0] ?? 21;
    const endMidi = whites[whites.length - 1] ?? 108;
    return { whites, blacks, startMidi, endMidi };
  }, [clampedStart, clampedCount]);

  const keyLabelsByMidi = useMemo(() => {
    const labels = new Map<number, string>();
    let minWhite = TOTAL_WHITE_KEYS;
    let maxWhite = 0;
    keyMap.forEach((binding) => {
      labels.set(binding.midi, binding.label);
      const wIdx = midiToWhiteIndex(binding.midi);
      if (wIdx < minWhite) minWhite = wIdx;
      if (wIdx > maxWhite) maxWhite = wIdx;
    });
    return { labels, minWhite, maxWhite };
  }, [keyMap]);

  const releaseAllPointers = useCallback(() => {
    if (pointerNotes.current.size === 0) return;
    pointerNotes.current.forEach((entry) => {
      if (entry.midi >= 0) {
        callbacksRef.current.onNoteOff(entry.midi);
      }
    });
    pointerNotes.current.clear();
  }, []);

  const releaseSinglePointer = useCallback((pointerId: number) => {
    const active = pointerNotes.current.get(pointerId);
    if (!active) return;
    if (active.midi >= 0) {
      callbacksRef.current.onNoteOff(active.midi);
    }
    pointerNotes.current.delete(pointerId);
  }, []);

  useEffect(() => {
    const handleWindowPointerEnd = (event: PointerEvent) => {
      releaseSinglePointer(event.pointerId);
    };
    const handleWindowBlur = () => {
      releaseAllPointers();
    };
    window.addEventListener('pointerup', handleWindowPointerEnd);
    window.addEventListener('pointercancel', handleWindowPointerEnd);
    window.addEventListener('blur', handleWindowBlur);
    return () => {
      window.removeEventListener('pointerup', handleWindowPointerEnd);
      window.removeEventListener('pointercancel', handleWindowPointerEnd);
      window.removeEventListener('blur', handleWindowBlur);
      releaseAllPointers();
    };
  }, [releaseAllPointers, releaseSinglePointer]);

  const computeVelocity = (
    event: React.PointerEvent,
    rect: DOMRect,
    velocityScale = 1,
  ) => {
    const yRatio = clamp((event.clientY - rect.top) / Math.max(1, rect.height), 0, 1);
    let velocity = baseVelocity * (0.76 + yRatio * 0.3) * velocityScale;
    if (event.pointerType === 'pen' && event.pressure > 0) {
      velocity = baseVelocity * (0.58 + clamp(event.pressure, 0, 1) * 0.54) * velocityScale;
    }
    return clamp(velocity, 0.12, 1);
  };

  const handleKeybedPointerDown = (event: React.PointerEvent<HTMLDivElement>) => {
    if (event.pointerType === 'mouse' && event.button !== 0) return;
    if (pointerNotes.current.has(event.pointerId)) return;
    const hit = findKeyAtPoint(event.clientX, event.clientY);
    if (!hit) return;
    if (event.pointerType !== 'touch') {
      event.preventDefault();
    }
    const velocity = computeVelocity(event, hit.rect, 1);
    pointerNotes.current.set(event.pointerId, { midi: hit.midi, velocity });
    callbacksRef.current.onNoteOn(hit.midi, velocity);
  };

  const handleKeybedPointerMove = (event: React.PointerEvent<HTMLDivElement>) => {
    const active = pointerNotes.current.get(event.pointerId);
    if (!active) return;

    if (event.pointerType === 'mouse' && (event.buttons & 1) === 0) {
      releaseSinglePointer(event.pointerId);
      return;
    }

    const hit = findKeyAtPoint(event.clientX, event.clientY);
    if (!hit) {
      if (active.midi >= 0) {
        callbacksRef.current.onNoteOff(active.midi);
        pointerNotes.current.set(event.pointerId, { midi: -1, velocity: active.velocity });
      }
      return;
    }

    if (hit.midi === active.midi) return;
    if (active.midi >= 0) {
      callbacksRef.current.onNoteOff(active.midi);
    }
    const velocity = computeVelocity(event, hit.rect, 0.94);
    pointerNotes.current.set(event.pointerId, { midi: hit.midi, velocity });
    callbacksRef.current.onNoteOn(hit.midi, velocity);
  };

  const handleKeybedPointerEnd = (event: React.PointerEvent<HTMLDivElement>) => {
    releaseSinglePointer(event.pointerId);
  };

  /* Minimap interaction */
  const handleMinimapPointerDown = (event: React.PointerEvent<HTMLDivElement>) => {
    if (event.pointerType === 'mouse' && event.button !== 0) return;
    const track = minimapTrackRef.current;
    if (!track) return;
    event.preventDefault();
    track.setPointerCapture(event.pointerId);

    const rect = track.getBoundingClientRect();
    const clickRatio = clamp((event.clientX - rect.left) / Math.max(1, rect.width), 0, 1);
    const clickWhite = clickRatio * TOTAL_WHITE_KEYS;

    const insideWindow =
      clickWhite >= clampedStart && clickWhite <= clampedStart + clampedCount;
    if (insideWindow) {
      minimapDragRef.current = {
        pointerId: event.pointerId,
        grabOffsetWhites: clickWhite - clampedStart,
      };
    } else {
      const centeredStart = clamp(
        Math.round(clickWhite - clampedCount / 2),
        0,
        maxStart,
      );
      minimapDragRef.current = {
        pointerId: event.pointerId,
        grabOffsetWhites: clampedCount / 2,
      };
      onViewportChange(centeredStart, clampedCount, true);
    }
  };

  const handleMinimapPointerMove = (event: React.PointerEvent<HTMLDivElement>) => {
    const drag = minimapDragRef.current;
    if (!drag || drag.pointerId !== event.pointerId) return;
    const track = minimapTrackRef.current;
    if (!track) return;
    const rect = track.getBoundingClientRect();
    const ratio = clamp((event.clientX - rect.left) / Math.max(1, rect.width), 0, 1);
    const pointerWhite = ratio * TOTAL_WHITE_KEYS;
    const nextStart = clamp(
      Math.round(pointerWhite - drag.grabOffsetWhites),
      0,
      maxStart,
    );
    if (nextStart !== clampedStart) {
      onViewportChange(nextStart, clampedCount, true);
    }
  };

  const handleMinimapPointerEnd = (event: React.PointerEvent<HTMLDivElement>) => {
    const drag = minimapDragRef.current;
    if (!drag || drag.pointerId !== event.pointerId) return;
    minimapDragRef.current = null;
    if (event.currentTarget.hasPointerCapture(event.pointerId)) {
      event.currentTarget.releasePointerCapture(event.pointerId);
    }
  };

  const handleMinimapKeyDown = (event: React.KeyboardEvent<HTMLDivElement>) => {
    const step = event.shiftKey ? 7 : 1;
    if (event.key === 'ArrowLeft') {
      event.preventDefault();
      onViewportChange(clamp(clampedStart - step, 0, maxStart), clampedCount, true);
    } else if (event.key === 'ArrowRight') {
      event.preventDefault();
      onViewportChange(clamp(clampedStart + step, 0, maxStart), clampedCount, true);
    } else if (event.key === 'Home') {
      event.preventDefault();
      onViewportChange(0, clampedCount, true);
    } else if (event.key === 'End') {
      event.preventDefault();
      onViewportChange(maxStart, clampedCount, true);
    }
  };

  const handleZoomSelect = (nextCount: number) => {
    const currentCenter = clampedStart + clampedCount / 2;
    const nextMaxStart = Math.max(0, TOTAL_WHITE_KEYS - nextCount);
    const nextStart = clamp(Math.round(currentCenter - nextCount / 2), 0, nextMaxStart);
    onViewportChange(nextStart, nextCount, true);
  };

  const whiteWidth = 100 / layout.whites.length;
  const blackWidth = whiteWidth * BLACK_WIDTH_RATIO;

  const formatWhiteLabel = (midi: number): string | null => {
    if (labelMode === 'clean') return null;
    if (labelMode === 'c-only') return midi % 12 === 0 ? midiToName(midi) : null;
    if (labelMode === 'solfege') {
      const solf = midiToSolfege(midi);
      return midi % 12 === 0 ? `${solf}${Math.floor(midi / 12) - 1}` : solf;
    }
    return midiToName(midi);
  };

  const windowLeftPct = (clampedStart / TOTAL_WHITE_KEYS) * 100;
  const windowWidthPct = (clampedCount / TOTAL_WHITE_KEYS) * 100;
  const kbdRangeLeftPct = (keyLabelsByMidi.minWhite / TOTAL_WHITE_KEYS) * 100;
  const kbdRangeWidthPct =
    ((Math.max(keyLabelsByMidi.maxWhite - keyLabelsByMidi.minWhite + 1, 1)) /
      TOTAL_WHITE_KEYS) *
    100;

  return (
    <div className="piano-shell">
      <div className="piano-navigator">
        <div className="nav-brand-group">
          <span className="nav-wordmark">NOCTURNE</span>
          <span className="nav-range-pill" aria-live="polite">
            {midiToName(layout.startMidi)}–{midiToName(layout.endMidi)}
          </span>
        </div>

        <div
          ref={minimapTrackRef}
          className="minimap-track"
          role="slider"
          tabIndex={0}
          aria-label="88 键音域导航，点击跳转或拖动平移"
          aria-valuemin={0}
          aria-valuemax={maxStart}
          aria-valuenow={clampedStart}
          aria-valuetext={`${midiToName(layout.startMidi)} 至 ${midiToName(layout.endMidi)}`}
          onPointerDown={handleMinimapPointerDown}
          onPointerMove={handleMinimapPointerMove}
          onPointerUp={handleMinimapPointerEnd}
          onPointerCancel={handleMinimapPointerEnd}
          onKeyDown={handleMinimapKeyDown}
        >
          <div className="minimap-keys" aria-hidden="true">
            {ALL_88_WHITES.map((midi, idx) => {
              const isUser = userHeldNotes.has(midi);
              const isSong = songHeldNotes.has(midi);
              const isSustained = !isUser && !isSong && sustainedNotes.has(midi);
              const isMiddleC = midi === 60;
              return (
                <span
                  key={midi}
                  className={[
                    'minimap-white',
                    isMiddleC ? 'is-middle-c' : '',
                    isUser ? 'is-user' : '',
                    isSong ? 'is-song' : '',
                    isSustained ? 'is-sustained' : '',
                  ]
                    .filter(Boolean)
                    .join(' ')}
                  style={{
                    left: `${(idx / TOTAL_WHITE_KEYS) * 100}%`,
                    width: `${100 / TOTAL_WHITE_KEYS}%`,
                  }}
                />
              );
            })}
            {ALL_88_BLACKS.map(({ midi, boundary, offset }) => {
              const isUser = userHeldNotes.has(midi);
              const isSong = songHeldNotes.has(midi);
              const isSustained = !isUser && !isSong && sustainedNotes.has(midi);
              const centerPct = ((boundary + offset) / TOTAL_WHITE_KEYS) * 100;
              return (
                <span
                  key={midi}
                  className={[
                    'minimap-black',
                    isUser ? 'is-user' : '',
                    isSong ? 'is-song' : '',
                    isSustained ? 'is-sustained' : '',
                  ]
                    .filter(Boolean)
                    .join(' ')}
                  style={{
                    left: `${centerPct - MINIMAP_BLACK_WIDTH / 2}%`,
                    width: `${MINIMAP_BLACK_WIDTH}%`,
                  }}
                />
              );
            })}
            <span
              className="minimap-kbd-bar"
              style={{
                left: `${kbdRangeLeftPct}%`,
                width: `${kbdRangeWidthPct}%`,
              }}
            />
          </div>

          <div
            className="minimap-window"
            style={{
              left: `${windowLeftPct}%`,
              width: `${windowWidthPct}%`,
            }}
            aria-hidden="true"
          />
        </div>

        <div className="zoom-presets" role="group" aria-label="可见音域缩放">
          {ZOOM_PRESETS.map((preset) => (
            <button
              key={preset.whites}
              type="button"
              className={clampedCount === preset.whites ? 'is-selected' : ''}
              aria-pressed={clampedCount === preset.whites}
              title={`显示 ${preset.label}`}
              onClick={(event) => {
                handleZoomSelect(preset.whites);
                event.currentTarget.blur();
              }}
            >
              <span className="zoom-full">{preset.label}</span>
              <span className="zoom-short">{preset.shortLabel}</span>
            </button>
          ))}
        </div>
      </div>

      <div className="keybed">
        <div className="keys-viewport">
          <div
            className="keyboard-inner"
            role="group"
            aria-label={`钢琴键盘，${midiToName(layout.startMidi)} 至 ${midiToName(layout.endMidi)}`}
            onPointerDown={handleKeybedPointerDown}
            onPointerMove={handleKeybedPointerMove}
            onPointerUp={handleKeybedPointerEnd}
            onPointerCancel={handleKeybedPointerEnd}
          >
            {layout.whites.map((midi, whiteIndex) => {
              const isUserActive = userHeldNotes.has(midi);
              const isSongActive = songHeldNotes.has(midi);
              const isSustained = !isUserActive && !isSongActive && sustainedNotes.has(midi);
              const hint = showKeyHints ? keyLabelsByMidi.labels.get(midi) : undefined;
              const noteLabel = formatWhiteLabel(midi);
              const isC = midi % 12 === 0;
              const isMiddleC = midi === 60;
              return (
                <button
                  key={midi}
                  type="button"
                  tabIndex={-1}
                  aria-label={`${midiToName(midi)} 琴键`}
                  aria-pressed={isUserActive || isSongActive}
                  data-midi={midi}
                  className={[
                    'piano-key',
                    'white-key',
                    isUserActive ? 'is-active' : '',
                    isSongActive ? 'is-song-active' : '',
                    isSustained ? 'is-sustained' : '',
                    isC ? 'is-c-key' : '',
                    isMiddleC ? 'is-middle-c' : '',
                  ]
                    .filter(Boolean)
                    .join(' ')}
                  style={{
                    left: `${whiteIndex * whiteWidth}%`,
                    width: `${whiteWidth}%`,
                  }}
                >
                  <span className="key-response" aria-hidden="true" />
                  {isMiddleC && <span className="middle-c-pip" aria-hidden="true" />}
                  {noteLabel && <span className="note-name">{noteLabel}</span>}
                  {hint && <span className="key-hint">{hint}</span>}
                </button>
              );
            })}

            {layout.blacks.map(({ midi, localBoundary, offset }) => {
              const isUserActive = userHeldNotes.has(midi);
              const isSongActive = songHeldNotes.has(midi);
              const isSustained = !isUserActive && !isSongActive && sustainedNotes.has(midi);
              const hint = showKeyHints ? keyLabelsByMidi.labels.get(midi) : undefined;
              const centerPct = (localBoundary + offset) * whiteWidth;
              return (
                <button
                  key={midi}
                  type="button"
                  tabIndex={-1}
                  aria-label={`${midiToName(midi)} 琴键`}
                  aria-pressed={isUserActive || isSongActive}
                  data-midi={midi}
                  className={[
                    'piano-key',
                    'black-key',
                    isUserActive ? 'is-active' : '',
                    isSongActive ? 'is-song-active' : '',
                    isSustained ? 'is-sustained' : '',
                  ]
                    .filter(Boolean)
                    .join(' ')}
                  style={{
                    left: `${centerPct - blackWidth / 2}%`,
                    width: `${blackWidth}%`,
                  }}
                >
                  <span className="black-key-shine" aria-hidden="true" />
                  {hint && <span className="key-hint">{hint}</span>}
                </button>
              );
            })}
          </div>
        </div>
      </div>

      <div className="pedal-rail">
        <div className="rail-caption rail-caption-left">
          <span className="rail-line" />
          <span>3-PEDAL EXPRESSION</span>
        </div>
        <div className="pedal-assembly" role="group" aria-label="钢琴踏板（点击锁存或使用键盘按住）">
          <button
            type="button"
            tabIndex={0}
            aria-pressed={softOn}
            className={`pedal-button${softOn ? ' is-down' : ''}${softLatched ? ' is-latched' : ''}`}
            aria-label="柔音踏板，点击切换锁存或按住 Shift"
            title="柔音踏板 · 点击锁存 / 按住 Shift"
            onClick={(event) => {
              onTogglePedalLatch('soft');
              if (event.detail > 0) event.currentTarget.blur();
            }}
          >
            <span className="pedal-metal" />
            <span className="pedal-label">
              柔音{softLatched ? ' · 锁' : ''}
            </span>
          </button>
          <button
            type="button"
            tabIndex={0}
            aria-pressed={sostenutoOn}
            className={`pedal-button${sostenutoOn ? ' is-down' : ''}${sostenutoLatched ? ' is-latched' : ''}`}
            aria-label="选择延音踏板，点击切换锁存以保留当前琴音"
            title="选择延音踏板 · 点击锁存 / Alt+S"
            onClick={(event) => {
              onTogglePedalLatch('sostenuto');
              if (event.detail > 0) event.currentTarget.blur();
            }}
          >
            <span className="pedal-metal" />
            <span className="pedal-label">
              选择延音{sostenutoLatched ? ' · 锁' : ''}
            </span>
          </button>
          <button
            type="button"
            tabIndex={0}
            aria-pressed={sustainOn}
            className={`pedal-button pedal-button-primary${sustainOn ? ' is-down' : ''}${sustainLatched ? ' is-latched' : ''}`}
            aria-label="延音踏板，点击切换锁存或按住空格键"
            title="延音踏板 · 点击锁存 / 按住空格键"
            onClick={(event) => {
              onTogglePedalLatch('sustain');
              if (event.detail > 0) event.currentTarget.blur();
            }}
          >
            <span className="pedal-metal" />
            <span className="pedal-label">
              延音{sustainLatched ? ' · 锁' : ''}
            </span>
          </button>
        </div>
        <div className="rail-caption rail-caption-right">
          <span>SPACE · SUSTAIN</span>
          <span className="rail-line" />
        </div>
      </div>
    </div>
  );
}
