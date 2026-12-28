import { Download, ListMusic, Pause, Play, Square } from 'lucide-react';
import { clamp, formatClock, formatShortClock } from '../audio/music';
import type { Take } from '../types';

interface RecorderCardProps {
  isRecording: boolean;
  isArmed: boolean;
  elapsedMs: number;
  takes: Take[];
  playingTakeId: string | null;
  takePlaying: boolean;
  takePositionMs: number;
  takeDurationMs: number;
  onToggleRecording: () => void;
  onPlayOrToggleTake: (take: Take) => void;
  onSeekTake: (ratio: number) => void;
  onExportTake: (take: Take) => void;
  onOpenLibrary: () => void;
}

export function RecorderCard({
  isRecording,
  isArmed,
  elapsedMs,
  takes,
  playingTakeId,
  takePlaying,
  takePositionMs,
  takeDurationMs,
  onToggleRecording,
  onPlayOrToggleTake,
  onSeekTake,
  onExportTake,
  onOpenLibrary,
}: RecorderCardProps) {
  const activePlayingTake = playingTakeId
    ? takes.find((take) => take.id === playingTakeId) ?? null
    : null;
  const displayTake = activePlayingTake ?? takes[0] ?? null;
  const isDisplayingActiveTake = Boolean(displayTake && displayTake.id === playingTakeId);
  const progress =
    isDisplayingActiveTake && takeDurationMs > 0
      ? clamp(takePositionMs / takeDurationMs, 0, 1)
      : 0;

  let statusLabel = '准备就绪';
  if (isRecording) {
    statusLabel = isArmed ? '等待首个音符…' : '正在录音';
  } else if (activePlayingTake) {
    statusLabel = takePlaying ? '正在回放' : '回放已暂停';
  }

  let timerText = '00:00';
  if (isRecording) {
    timerText = formatClock(elapsedMs);
  } else if (activePlayingTake) {
    timerText = `${formatShortClock(takePositionMs)} / ${formatShortClock(takeDurationMs)}`;
  } else if (displayTake) {
    timerText = formatShortClock(displayTake.durationMs);
  }

  return (
    <section
      className={`record-card glass-card${isRecording ? ' is-recording' : ''}`}
      aria-label="录音"
    >
      <div className="card-kicker-row">
        <div>
          <span className="card-kicker">TAKE RECORDER</span>
          <h2 className="card-title">捕捉灵感</h2>
        </div>
        <button
          type="button"
          className="text-button"
          onClick={(event) => {
            onOpenLibrary();
            if (event.detail > 0) event.currentTarget.blur();
          }}
        >
          <ListMusic size={14} />
          {takes.length > 0 ? `全部 ${takes.length}` : '录音手记'}
        </button>
      </div>

      <div className="record-body">
        <button
          type="button"
          className={`record-button${isRecording ? ' is-active' : ''}`}
          aria-label={isRecording ? '停止录音' : '开始录音'}
          onClick={(event) => {
            onToggleRecording();
            if (event.detail > 0) event.currentTarget.blur();
          }}
        >
          <span className="record-ring" aria-hidden="true" />
          {isRecording ? (
            <Square size={16} fill="currentColor" />
          ) : (
            <span className="record-dot" />
          )}
        </button>
        <div className="record-status">
          <span className="record-status-label">{statusLabel}</span>
          <strong className="record-timer">{timerText}</strong>
        </div>
        <div
          className={`record-wave${(isRecording && !isArmed) || takePlaying ? ' is-animated' : ''}`}
          aria-hidden="true"
        >
          {[7, 13, 19, 11, 23, 16, 9, 18, 12, 21, 8, 15].map((height, index) => (
            <span
              key={index}
              style={{ height: `${height}px`, animationDelay: `${index * -0.09}s` }}
            />
          ))}
        </div>
      </div>

      {displayTake ? (
        <div className="latest-take-wrap">
          <div className="latest-take">
            <div className="latest-take-copy">
              <span className="latest-take-label">
                {isDisplayingActiveTake ? 'NOW PLAYING' : 'RECENT TAKE'}
              </span>
              <strong>{displayTake.name}</strong>
              <span>
                {displayTake.noteCount} 个音符 · {formatShortClock(displayTake.durationMs)}
              </span>
            </div>
            <div className="latest-take-actions">
              <button
                type="button"
                className="round-action round-action-primary"
                aria-label={
                  isDisplayingActiveTake && takePlaying
                    ? `暂停回放${displayTake.name}`
                    : `回放${displayTake.name}`
                }
                onClick={(event) => {
                  onPlayOrToggleTake(displayTake);
                  if (event.detail > 0) event.currentTarget.blur();
                }}
              >
                {isDisplayingActiveTake && takePlaying ? (
                  <Pause size={15} fill="currentColor" />
                ) : (
                  <Play size={15} fill="currentColor" />
                )}
              </button>
              <button
                type="button"
                className="round-action"
                aria-label={`导出${displayTake.name}为 MIDI`}
                onClick={(event) => {
                  onExportTake(displayTake);
                  if (event.detail > 0) event.currentTarget.blur();
                }}
              >
                <Download size={15} />
              </button>
            </div>
          </div>

          {isDisplayingActiveTake && (
            <div
              className="seek-bar take-seek-bar"
              role="slider"
              tabIndex={0}
              aria-label="录音回放进度"
              aria-valuemin={0}
              aria-valuemax={100}
              aria-valuenow={Math.round(progress * 100)}
              onPointerDown={(event) => {
                event.preventDefault();
                const rect = event.currentTarget.getBoundingClientRect();
                const ratio = clamp((event.clientX - rect.left) / Math.max(1, rect.width), 0, 1);
                onSeekTake(ratio);
              }}
              onKeyDown={(event) => {
                if (event.key === 'ArrowLeft') {
                  event.preventDefault();
                  onSeekTake(clamp(progress - 0.05, 0, 1));
                } else if (event.key === 'ArrowRight') {
                  event.preventDefault();
                  onSeekTake(clamp(progress + 0.05, 0, 1));
                }
              }}
            >
              <div className="seek-bar-track">
                <span className="seek-bar-fill" style={{ width: `${progress * 100}%` }} />
              </div>
            </div>
          )}
        </div>
      ) : (
        <p className="record-empty">
          {isRecording
            ? '按下第一个琴键自动开始计时，琴音与三踏板都会被完整记录。'
            : '录下一段旋律，随时回放、重命名或导出为标准 MIDI 文件。'}
        </p>
      )}
    </section>
  );
}
