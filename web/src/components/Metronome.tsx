import { useEffect, useRef, useState } from 'react';
import { Minus, Pause, Play, Plus, RotateCcw, Volume2 } from 'lucide-react';
import type { AudioEngine } from '../audio/AudioEngine';
import { clamp } from '../audio/music';
import type { MetronomeTone, TimeSignature } from '../types';

interface MetronomeProps {
  engine: AudioEngine;
  active: boolean;
  bpm: number;
  onBpmChange: (bpm: number) => void;
  onActiveChange: (active: boolean) => void;
}

interface SignatureConfig {
  id: TimeSignature;
  pulses: number;
  intervalMultiplier: number;
  groupSize: number;
  secondaryAccent: number | null;
}

interface VisualBeat {
  time: number;
  pulse: number;
  startsMainBeat: boolean;
  mainBeatDuration: number;
}

const SIGNATURES: SignatureConfig[] = [
  { id: '2/4', pulses: 2, intervalMultiplier: 1, groupSize: 1, secondaryAccent: null },
  { id: '3/4', pulses: 3, intervalMultiplier: 1, groupSize: 1, secondaryAccent: null },
  { id: '4/4', pulses: 4, intervalMultiplier: 1, groupSize: 1, secondaryAccent: null },
  { id: '6/8', pulses: 6, intervalMultiplier: 0.5, groupSize: 3, secondaryAccent: 3 },
];

export const MIN_BPM = 40;
export const MAX_BPM = 220;
const MAX_SWING_ANGLE = 23;

function getSignature(id: TimeSignature): SignatureConfig {
  return SIGNATURES.find((signature) => signature.id === id) ?? SIGNATURES[2];
}

function getTempoName(bpm: number): { italian: string; chinese: string } {
  if (bpm <= 54) return { italian: 'Largo', chinese: '广板' };
  if (bpm <= 68) return { italian: 'Adagio', chinese: '柔板' };
  if (bpm <= 86) return { italian: 'Andante', chinese: '行板' };
  if (bpm <= 108) return { italian: 'Moderato', chinese: '中板' };
  if (bpm <= 138) return { italian: 'Allegro', chinese: '快板' };
  if (bpm <= 168) return { italian: 'Vivace', chinese: '活泼' };
  return { italian: 'Presto', chinese: '急板' };
}

export function Metronome({
  engine,
  active,
  bpm,
  onBpmChange,
  onActiveChange,
}: MetronomeProps) {
  const [signatureId, setSignatureId] = useState<TimeSignature>('4/4');
  const [tone, setTone] = useState<MetronomeTone>('wood');
  const [subdivision, setSubdivision] = useState(false);
  const [metroVolume, setMetroVolume] = useState(85);
  const [currentPulse, setCurrentPulse] = useState(-1);
  const [tapCount, setTapCount] = useState(0);
  const [editingBpm, setEditingBpm] = useState(false);
  const [bpmDraft, setBpmDraft] = useState(String(bpm));

  const pendulumStageRef = useRef<HTMLDivElement>(null);
  const bpmInputRef = useRef<HTMLInputElement>(null);
  const bpmRef = useRef(bpm);
  const toneRef = useRef(tone);
  const subdivisionRef = useRef(subdivision);
  const tapTimesRef = useRef<number[]>([]);
  const tapResetTimerRef = useRef<number | null>(null);
  const holdTimeoutRef = useRef<number | null>(null);
  const holdIntervalRef = useRef<number | null>(null);
  const pointerSteppedRef = useRef(false);

  bpmRef.current = bpm;
  toneRef.current = tone;
  subdivisionRef.current = subdivision;

  useEffect(() => {
    engine.setMetronomeVolume(metroVolume / 100);
  }, [engine, metroVolume]);

  useEffect(() => {
    if (editingBpm) {
      setBpmDraft(String(bpm));
      window.setTimeout(() => {
        bpmInputRef.current?.focus();
        bpmInputRef.current?.select();
      }, 0);
    }
  }, [editingBpm, bpm]);

  useEffect(() => {
    if (!active) {
      setCurrentPulse(-1);
      pendulumStageRef.current?.style.setProperty('--pendulum-angle', '0deg');
      return undefined;
    }

    let context: AudioContext;
    try {
      context = engine.startContext();
    } catch {
      onActiveChange(false);
      return undefined;
    }

    const prefersReducedMotion =
      typeof window !== 'undefined' &&
      window.matchMedia('(prefers-reduced-motion: reduce)').matches;

    const signature = getSignature(signatureId);
    const queue: VisualBeat[] = [];
    const scheduledClicks: Array<{ time: number; cancel: () => void }> = [];
    let schedulerTimer = 0;
    let animationFrame = 0;
    let nextPulseIndex = 0;
    const firstBeatAt = context.currentTime + 0.075;
    let nextPulseTime = firstBeatAt;
    let lastMainBeatAt = firstBeatAt;
    let mainBeatDuration =
      (60 / bpmRef.current) * signature.intervalMultiplier * signature.groupSize;
    let swingDirection = 1;

    const scheduleAhead = () => {
      const lookAhead = 0.11;
      while (nextPulseTime < context.currentTime + lookAhead) {
        const liveSignature = getSignature(signatureId);
        const currentBpm = bpmRef.current;
        const pulseInterval =
          (60 / currentBpm) * (4 / Number(liveSignature.id.split('/')[1]));
        const pulse = nextPulseIndex;
        const accentLevel: 0 | 1 | 2 =
          pulse === 0 ? 2 : liveSignature.secondaryAccent === pulse ? 1 : 0;
        const isCompound = liveSignature.id === '6/8';

        const mainClick = engine.scheduleClick(nextPulseTime, accentLevel, toneRef.current);
        scheduledClicks.push({ time: nextPulseTime, cancel: mainClick });
        if (subdivisionRef.current) {
          const offbeatTime = nextPulseTime + pulseInterval / 2;
          const offbeatClick = engine.scheduleClick(
            offbeatTime,
            0,
            toneRef.current,
            isCompound ? 0.45 : 0.52,
          );
          scheduledClicks.push({ time: offbeatTime, cancel: offbeatClick });
        }

        const startsMainBeat = !isCompound || pulse % liveSignature.groupSize === 0;
        const plannedMainBeatDuration = pulseInterval * liveSignature.groupSize;
        queue.push({
          time: nextPulseTime,
          pulse,
          startsMainBeat,
          mainBeatDuration: plannedMainBeatDuration,
        });

        nextPulseTime += pulseInterval;
        nextPulseIndex = (nextPulseIndex + 1) % liveSignature.pulses;
      }
    };

    const animate = () => {
      const now = context.currentTime;
      while (scheduledClicks.length > 0 && scheduledClicks[0].time < now - 0.25) {
        scheduledClicks.shift();
      }
      while (queue.length > 0 && queue[0].time <= now + 0.012) {
        const visualBeat = queue.shift();
        if (!visualBeat) break;
        setCurrentPulse(visualBeat.pulse);
        if (visualBeat.startsMainBeat) {
          lastMainBeatAt = visualBeat.time;
          mainBeatDuration = visualBeat.mainBeatDuration;
          swingDirection *= -1;
        }
      }

      if (prefersReducedMotion) {
        pendulumStageRef.current?.style.setProperty('--pendulum-angle', '0deg');
      } else {
        const elapsed = Math.max(0, now - lastMainBeatAt);
        const phase = clamp(elapsed / Math.max(0.1, mainBeatDuration), 0, 1);
        const angle = swingDirection * MAX_SWING_ANGLE * Math.cos(Math.PI * phase);
        pendulumStageRef.current?.style.setProperty('--pendulum-angle', `${angle.toFixed(2)}deg`);
      }
      animationFrame = window.requestAnimationFrame(animate);
    };

    scheduleAhead();
    schedulerTimer = window.setInterval(scheduleAhead, 25);
    animationFrame = window.requestAnimationFrame(animate);

    return () => {
      window.clearInterval(schedulerTimer);
      window.cancelAnimationFrame(animationFrame);
      scheduledClicks.forEach((click) => click.cancel());
      scheduledClicks.length = 0;
      queue.length = 0;
      pendulumStageRef.current?.style.setProperty('--pendulum-angle', '0deg');
    };
  }, [active, engine, onActiveChange, signatureId]);

  const stopHold = () => {
    if (holdTimeoutRef.current !== null) {
      window.clearTimeout(holdTimeoutRef.current);
      holdTimeoutRef.current = null;
    }
    if (holdIntervalRef.current !== null) {
      window.clearInterval(holdIntervalRef.current);
      holdIntervalRef.current = null;
    }
  };

  useEffect(
    () => () => {
      if (tapResetTimerRef.current) window.clearTimeout(tapResetTimerRef.current);
      stopHold();
    },
    [],
  );

  const updateBpm = (next: number) => {
    onBpmChange(Math.round(clamp(next, MIN_BPM, MAX_BPM)));
  };

  const startStepHold = (direction: -1 | 1, shiftKey: boolean) => {
    stopHold();
    pointerSteppedRef.current = true;
    const step = direction * (shiftKey ? 5 : 1);
    updateBpm(bpmRef.current + step);
    holdTimeoutRef.current = window.setTimeout(() => {
      holdIntervalRef.current = window.setInterval(() => {
        updateBpm(bpmRef.current + step);
      }, 75);
    }, 360);
  };

  const commitBpmDraft = () => {
    const parsed = Number(bpmDraft);
    if (Number.isFinite(parsed) && bpmDraft.trim() !== '') {
      updateBpm(parsed);
    }
    setEditingBpm(false);
  };

  const handleTap = () => {
    const now = performance.now();
    const recent = tapTimesRef.current.filter((time) => now - time < 2_500);
    recent.push(now);
    tapTimesRef.current = recent.slice(-6);
    setTapCount(tapTimesRef.current.length);

    if (recent.length >= 2) {
      const intervals = recent.slice(1).map((time, index) => time - recent[index]);
      const average = intervals.reduce((sum, interval) => sum + interval, 0) / intervals.length;
      updateBpm(60_000 / average);
    }

    if (tapResetTimerRef.current) window.clearTimeout(tapResetTimerRef.current);
    tapResetTimerRef.current = window.setTimeout(() => {
      tapTimesRef.current = [];
      setTapCount(0);
    }, 2_500);
  };

  const signature = getSignature(signatureId);
  const tempoName = getTempoName(bpm);
  const safePulse = currentPulse >= 0 ? currentPulse : 0;
  const subdivisionLabel = signatureId === '6/8' ? '十六分细分' : '八分细分';

  return (
    <section className={`metro-card glass-card${active ? ' is-running' : ''}`} aria-label="节拍器">
      <div className="card-kicker-row">
        <div className="card-kicker-head">
          <span className="card-kicker">METRONOME</span>
          <div className="card-title-inline">
            <h2 className="card-title">节拍器</h2>
            <span className="shortcut-pill desktop-only-hint" title="快捷键启停节拍器">
              <kbd>`</kbd> / <kbd>Alt+M</kbd>
            </span>
          </div>
        </div>
        <span className={`status-pill${active ? ' status-pill-live' : ''}`}>
          <span className="status-dot" />
          {active ? 'RUNNING' : 'READY'}
        </span>
      </div>

      <div className="metro-main-grid">
        <div className="metro-left-col">
          <div className="tempo-readout">
            <div className="tempo-number-wrap">
              {editingBpm ? (
                <input
                  ref={bpmInputRef}
                  type="number"
                  className="tempo-number-input"
                  min={MIN_BPM}
                  max={MAX_BPM}
                  value={bpmDraft}
                  aria-label="输入节拍速度 BPM"
                  onChange={(event) => setBpmDraft(event.target.value)}
                  onBlur={commitBpmDraft}
                  onKeyDown={(event) => {
                    if (event.key === 'Enter') {
                      event.preventDefault();
                      commitBpmDraft();
                    } else if (event.key === 'Escape') {
                      event.preventDefault();
                      setEditingBpm(false);
                    }
                  }}
                />
              ) : (
                <button
                  type="button"
                  className="tempo-number-button"
                  title="点击直接输入速度"
                  aria-label={`当前速度 ${bpm} BPM，点击直接输入`}
                  onClick={() => setEditingBpm(true)}
                >
                  <span className="tempo-number">{bpm}</span>
                </button>
              )}
              <span className="tempo-unit">BPM</span>
            </div>
            <div className="tempo-caption">
              <strong>{tempoName.italian}</strong>
              <span>
                {tempoName.chinese} · {signatureId}
              </span>
            </div>
          </div>

          <div className="pendulum-stage" ref={pendulumStageRef}>
            <div
              className="beat-dot-row"
              aria-label={`当前是第 ${safePulse + 1} 拍，共 ${signature.pulses} 拍`}
            >
              {Array.from({ length: signature.pulses }, (_, index) => (
                <span
                  key={index}
                  className={[
                    'beat-dot',
                    index === 0 ? 'is-accent' : '',
                    signature.secondaryAccent === index ? 'is-secondary' : '',
                    currentPulse === index ? 'is-active' : '',
                    signature.id === '6/8' && index === 3 ? 'compound-break' : '',
                  ]
                    .filter(Boolean)
                    .join(' ')}
                />
              ))}
              <span className="beat-counter">
                {active ? `${safePulse + 1} / ${signature.pulses}` : `-- / ${signature.pulses}`}
              </span>
            </div>

            <div className="pendulum-gauge" aria-hidden="true">
              <span className="gauge-tick tick-1" />
              <span className="gauge-tick tick-2" />
              <span className="gauge-tick tick-3" />
              <span className="gauge-tick tick-4" />
              <span className="gauge-tick tick-5" />
            </div>
            <div className="pendulum-arm" aria-hidden="true">
              <span className="pendulum-weight" />
            </div>
            <button
              type="button"
              className="metro-transport"
              aria-label={active ? '暂停节拍器' : '启动节拍器'}
              onClick={(event) => {
                onActiveChange(!active);
                if (event.detail > 0) event.currentTarget.blur();
              }}
            >
              {active ? (
                <Pause size={17} fill="currentColor" />
              ) : (
                <Play size={17} fill="currentColor" />
              )}
            </button>
          </div>
        </div>

        <div className="metro-right-col">
          <div className="tempo-slider-row">
            <button
              type="button"
              className="icon-button icon-button-subtle"
              aria-label="降低速度（按住连调，Shift+点击 ±5）"
              title="降低速度 · Shift+点击 −5 · 长按连续调整"
              onPointerDown={(event) => {
                if (event.pointerType === 'mouse' && event.button !== 0) return;
                startStepHold(-1, event.shiftKey);
              }}
              onPointerUp={(event) => {
                stopHold();
                event.currentTarget.blur();
              }}
              onPointerLeave={stopHold}
              onPointerCancel={stopHold}
              onClick={(event) => {
                if (pointerSteppedRef.current) {
                  pointerSteppedRef.current = false;
                  return;
                }
                updateBpm(bpmRef.current - (event.shiftKey ? 5 : 1));
              }}
            >
              <Minus size={15} />
            </button>
            <input
              className="tempo-slider"
              type="range"
              min={MIN_BPM}
              max={MAX_BPM}
              step={1}
              value={bpm}
              aria-label="节拍速度"
              style={{
                ['--range-progress' as string]: `${((bpm - MIN_BPM) / (MAX_BPM - MIN_BPM)) * 100}%`,
              }}
              onChange={(event) => updateBpm(Number(event.target.value))}
              onPointerUp={(event) => event.currentTarget.blur()}
            />
            <button
              type="button"
              className="icon-button icon-button-subtle"
              aria-label="提高速度（按住连调，Shift+点击 ±5）"
              title="提高速度 · Shift+点击 +5 · 长按连续调整"
              onPointerDown={(event) => {
                if (event.pointerType === 'mouse' && event.button !== 0) return;
                startStepHold(1, event.shiftKey);
              }}
              onPointerUp={(event) => {
                stopHold();
                event.currentTarget.blur();
              }}
              onPointerLeave={stopHold}
              onPointerCancel={stopHold}
              onClick={(event) => {
                if (pointerSteppedRef.current) {
                  pointerSteppedRef.current = false;
                  return;
                }
                updateBpm(bpmRef.current + (event.shiftKey ? 5 : 1));
              }}
            >
              <Plus size={15} />
            </button>
          </div>

          <div className="metro-options">
            <div className="segmented-control meter-control" role="group" aria-label="拍号">
              {SIGNATURES.map((option) => (
                <button
                  key={option.id}
                  type="button"
                  className={option.id === signatureId ? 'is-selected' : ''}
                  aria-pressed={option.id === signatureId}
                  onClick={(event) => {
                    setSignatureId(option.id);
                    if (event.detail > 0) event.currentTarget.blur();
                  }}
                >
                  {option.id}
                </button>
              ))}
            </div>
            <button
              type="button"
              className={`option-chip${subdivision ? ' is-selected' : ''}`}
              title={
                signatureId === '6/8'
                  ? '在每个八分音符之间加入十六分细分提示'
                  : '在每拍之间加入八分音符提示'
              }
              aria-pressed={subdivision}
              onClick={(event) => {
                setSubdivision((value) => !value);
                if (event.detail > 0) event.currentTarget.blur();
              }}
            >
              {subdivisionLabel}
            </button>
          </div>

          <label className="metro-volume-row">
            <Volume2 size={14} aria-hidden="true" />
            <span className="metro-volume-label">节拍音量</span>
            <input
              type="range"
              className="tempo-slider"
              min={0}
              max={100}
              value={metroVolume}
              aria-label="节拍器独立音量"
              style={{ ['--range-progress' as string]: `${metroVolume}%` }}
              onChange={(event) => setMetroVolume(Number(event.target.value))}
              onPointerUp={(event) => event.currentTarget.blur()}
            />
            <span className="metro-volume-value">{metroVolume}%</span>
          </label>

          <div className="metro-footer">
            <div className="metro-tone-switch" role="group" aria-label="节拍器音色">
              <button
                type="button"
                aria-pressed={tone === 'wood'}
                className={tone === 'wood' ? 'is-selected' : ''}
                onClick={(event) => {
                  setTone('wood');
                  if (event.detail > 0) event.currentTarget.blur();
                }}
              >
                木鱼
              </button>
              <button
                type="button"
                aria-pressed={tone === 'electronic'}
                className={tone === 'electronic' ? 'is-selected' : ''}
                onClick={(event) => {
                  setTone('electronic');
                  if (event.detail > 0) event.currentTarget.blur();
                }}
              >
                电子
              </button>
            </div>
            <button
              type="button"
              className={`tap-button${tapCount > 0 ? ' is-tapping' : ''}`}
              onClick={(event) => {
                handleTap();
                if (event.detail > 0) event.currentTarget.blur();
              }}
            >
              {tapCount > 0 ? <RotateCcw size={13} /> : null}
              {tapCount > 0 ? `连击 ${tapCount}` : 'TAP 定速'}
            </button>
          </div>
        </div>
      </div>
    </section>
  );
}
