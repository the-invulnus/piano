import { Clock, Pause, Play, Repeat, Square } from 'lucide-react';
import { clamp, formatShortClock } from '../audio/music';
import type { Song, SongNote } from '../types';

interface SongbookProps {
  songs: Song[];
  activeSongId: string | null;
  isPlaying: boolean;
  positionMs: number;
  durationMs: number;
  speed: number;
  loop: boolean;
  onPlayOrToggleSong: (song: Song) => void;
  onStopSong: () => void;
  onSeekSong: (ratio: number) => void;
  onSpeedChange: (speed: number) => void;
  onToggleLoop: () => void;
}

interface MiniScoreProps {
  notes: SongNote[];
  totalBeats: number;
  isActive: boolean;
  progress: number;
}

const SPEED_OPTIONS = [0.5, 0.75, 1, 1.25];

function MiniScore({ notes, totalBeats, isActive, progress }: MiniScoreProps) {
  const safeTotal = Math.max(1, totalBeats);
  const pitches = notes.map((note) => note.midi);
  const minimumPitch = Math.min(...pitches, 48);
  const maximumPitch = Math.max(...pitches, 84);
  const pitchRange = Math.max(12, maximumPitch - minimumPitch);
  const playheadX = clamp(progress, 0, 1) * 240;

  return (
    <svg className="mini-score" viewBox="0 0 240 58" preserveAspectRatio="none" aria-hidden="true">
      {[11, 23, 35, 47].map((y) => (
        <line key={y} x1="0" x2="240" y1={y} y2={y} className="score-guide" />
      ))}
      {isActive && (
        <rect
          x="0"
          y="0"
          width={playheadX}
          height="58"
          className="score-played-bg"
        />
      )}
      {notes.map((note, index) => {
        const x = (note.beat / safeTotal) * 240;
        const width = Math.max(1.4, (note.duration / safeTotal) * 240);
        const y = 51 - ((note.midi - minimumPitch) / pitchRange) * 45;
        return (
          <rect
            key={`${note.midi}-${note.beat}-${index}`}
            x={Math.min(238.5, x)}
            y={y}
            width={Math.min(width, Math.max(1.2, 240 - x))}
            height={note.midi < 60 ? 1.8 : 2.5}
            rx={1}
            className={note.midi < 60 ? 'score-note score-note-bass' : 'score-note'}
          />
        );
      })}
      {isActive && (
        <line
          x1={playheadX}
          x2={playheadX}
          y1="2"
          y2="56"
          className="score-playhead"
        />
      )}
    </svg>
  );
}

function formatDuration(song: Song): string {
  const seconds = Math.round((song.totalBeats * 60) / song.bpm);
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
}

export function Songbook({
  songs,
  activeSongId,
  isPlaying,
  positionMs,
  durationMs,
  speed,
  loop,
  onPlayOrToggleSong,
  onStopSong,
  onSeekSong,
  onSpeedChange,
  onToggleLoop,
}: SongbookProps) {
  const activeSong = songs.find((song) => song.id === activeSongId) ?? null;
  const progress = durationMs > 0 ? clamp(positionMs / durationMs, 0, 1) : 0;

  const handleBarSeek = (event: React.PointerEvent<HTMLDivElement>) => {
    const rect = event.currentTarget.getBoundingClientRect();
    const ratio = clamp((event.clientX - rect.left) / Math.max(1, rect.width), 0, 1);
    onSeekSong(ratio);
  };

  return (
    <section className="songbook" id="songbook" aria-labelledby="songbook-title">
      <div className="section-heading">
        <div>
          <span className="eyebrow">CURATED ETUDES</span>
          <h2 id="songbook-title">今日练习曲</h2>
        </div>
        <p>支持合奏跟弹 · 变速 · 循环与随时拖动进度</p>
      </div>

      {activeSong && (
        <div className={`song-transport glass-card accent-${activeSong.accent}`} aria-label="练习曲播放控制">
          <div className="song-transport-left">
            <button
              type="button"
              className="round-action round-action-primary"
              aria-label={isPlaying ? `暂停${activeSong.title}` : `继续播放${activeSong.title}`}
              onClick={(event) => {
                onPlayOrToggleSong(activeSong);
                if (event.detail > 0) event.currentTarget.blur();
              }}
            >
              {isPlaying ? <Pause size={15} fill="currentColor" /> : <Play size={15} fill="currentColor" />}
            </button>
            <button
              type="button"
              className="round-action"
              aria-label="停止播放"
              title="停止播放"
              onClick={(event) => {
                onStopSong();
                if (event.detail > 0) event.currentTarget.blur();
              }}
            >
              <Square size={13} fill="currentColor" />
            </button>
            <div className="song-transport-meta">
              <strong>{activeSong.title}</strong>
              <span>
                {isPlaying ? '正在演奏 · 可随时跟弹' : '已暂停'} · ♩ = {Math.round(activeSong.bpm * speed)}
              </span>
            </div>
          </div>

          <div className="song-transport-seek">
            <span className="transport-time">{formatShortClock(positionMs)}</span>
            <div
              className="seek-bar"
              role="slider"
              tabIndex={0}
              aria-label="练习曲播放进度"
              aria-valuemin={0}
              aria-valuemax={100}
              aria-valuenow={Math.round(progress * 100)}
              onPointerDown={(event) => {
                event.preventDefault();
                handleBarSeek(event);
              }}
              onKeyDown={(event) => {
                if (event.key === 'ArrowLeft') {
                  event.preventDefault();
                  onSeekSong(clamp(progress - 0.05, 0, 1));
                } else if (event.key === 'ArrowRight') {
                  event.preventDefault();
                  onSeekSong(clamp(progress + 0.05, 0, 1));
                }
              }}
            >
              <div className="seek-bar-track">
                <span className="seek-bar-fill" style={{ width: `${progress * 100}%` }} />
              </div>
            </div>
            <span className="transport-time">{formatShortClock(durationMs)}</span>
          </div>

          <div className="song-transport-options">
            <div className="segmented-control speed-control" role="group" aria-label="播放速度">
              {SPEED_OPTIONS.map((option) => (
                <button
                  key={option}
                  type="button"
                  className={speed === option ? 'is-selected' : ''}
                  aria-pressed={speed === option}
                  onClick={(event) => {
                    onSpeedChange(option);
                    if (event.detail > 0) event.currentTarget.blur();
                  }}
                >
                  {option}×
                </button>
              ))}
            </div>
            <button
              type="button"
              className={`option-chip loop-chip${loop ? ' is-selected' : ''}`}
              aria-pressed={loop}
              title={loop ? '关闭单曲循环' : '开启单曲循环'}
              onClick={(event) => {
                onToggleLoop();
                if (event.detail > 0) event.currentTarget.blur();
              }}
            >
              <Repeat size={13} />
              循环
            </button>
          </div>
        </div>
      )}

      <div className="song-grid">
        {songs.map((song) => {
          const isActive = activeSongId === song.id;
          const isSongPlaying = isActive && isPlaying;
          return (
            <article
              key={song.id}
              className={`song-card accent-${song.accent}${isActive ? ' is-playing' : ''}`}
              onClick={() => onPlayOrToggleSong(song)}
            >
              <div className="song-card-top">
                <span className="song-tag">
                  {song.era} · {song.difficulty}
                </span>
                <button
                  type="button"
                  className="song-play"
                  aria-label={
                    isSongPlaying
                      ? `暂停${song.title}`
                      : isActive
                        ? `继续播放${song.title}`
                        : `试听${song.title}`
                  }
                  onClick={(event) => {
                    event.stopPropagation();
                    onPlayOrToggleSong(song);
                    if (event.detail > 0) event.currentTarget.blur();
                  }}
                >
                  {isSongPlaying ? (
                    <Pause size={15} fill="currentColor" />
                  ) : (
                    <Play size={15} fill="currentColor" />
                  )}
                </button>
              </div>
              <div className="song-card-copy">
                <h3>{song.title}</h3>
                <p>
                  {song.subtitle} · {song.composer}
                </p>
              </div>
              <div
                className={`song-score-wrap${isActive ? ' is-seekable' : ''}`}
                onClick={(event) => {
                  if (!isActive) return;
                  event.stopPropagation();
                  const rect = event.currentTarget.getBoundingClientRect();
                  const ratio = clamp((event.clientX - rect.left) / Math.max(1, rect.width), 0, 1);
                  onSeekSong(ratio);
                }}
              >
                <MiniScore
                  notes={song.notes}
                  totalBeats={song.totalBeats}
                  isActive={isActive}
                  progress={isActive ? progress : 0}
                />
              </div>
              <div className="song-card-footer">
                <span>
                  <Clock size={12} /> {formatDuration(song)}
                </span>
                <span>♩ = {song.bpm}</span>
              </div>
              {isActive && (
                <div className="song-progress" aria-hidden="true">
                  <span style={{ transform: `scaleX(${Math.max(0.01, progress)})` }} />
                </div>
              )}
            </article>
          );
        })}
      </div>
    </section>
  );
}
