import { useEffect, useRef, useState } from 'react';
import { Check, Clock, Download, Keyboard, Pause, Pencil, Play, Trash2, X } from 'lucide-react';
import { KEY_MAP_ROWS, KEYBOARD_BASE_MIDI } from '../data/keyboardMap';
import { clamp, formatShortClock, midiToName } from '../audio/music';
import type { Take } from '../types';

const FOCUSABLE_SELECTOR =
  'button:not([disabled]), [href], input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])';

function useModalDialog(
  onClose: () => void,
  dialogRef: React.RefObject<HTMLElement | null>,
) {
  useEffect(() => {
    const previousFocus = document.activeElement as HTMLElement | null;

    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        event.preventDefault();
        onClose();
        return;
      }

      if (event.key === 'Tab' && dialogRef.current) {
        const focusables = Array.from(
          dialogRef.current.querySelectorAll<HTMLElement>(FOCUSABLE_SELECTOR),
        ).filter((el) => el.offsetParent !== null);
        if (focusables.length === 0) return;

        const first = focusables[0];
        const last = focusables[focusables.length - 1];
        const active = document.activeElement as HTMLElement | null;

        if (event.shiftKey) {
          if (!active || active === first || !dialogRef.current.contains(active)) {
            event.preventDefault();
            last.focus();
          }
        } else if (!active || active === last || !dialogRef.current.contains(active)) {
          event.preventDefault();
          first.focus();
        }
      }
    };

    window.addEventListener('keydown', handleKeyDown);
    return () => {
      window.removeEventListener('keydown', handleKeyDown);
      if (previousFocus && typeof previousFocus.focus === 'function') {
        previousFocus.focus();
      }
    };
  }, [onClose, dialogRef]);
}

interface KeyboardGuideModalProps {
  octaveShift: number;
  onClose: () => void;
}

export function KeyboardGuideModal({ octaveShift, onClose }: KeyboardGuideModalProps) {
  const dialogRef = useRef<HTMLElement>(null);
  useModalDialog(onClose, dialogRef);

  const baseMidi = KEYBOARD_BASE_MIDI + octaveShift * 12;
  const fullRange = `${midiToName(baseMidi)}–${midiToName(baseMidi + 33)}`;
  const lowerRange = `${midiToName(baseMidi)} – ${midiToName(baseMidi + 11)}`;
  const upperRange = `${midiToName(baseMidi + 12)} – ${midiToName(baseMidi + 33)}`;

  return (
    <div
      className="modal-backdrop"
      role="presentation"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) onClose();
      }}
    >
      <section
        ref={dialogRef}
        className="modal-card keyboard-modal"
        role="dialog"
        aria-modal="true"
        aria-labelledby="keyboard-modal-title"
      >
        <header className="modal-header">
          <div>
            <span className="eyebrow">KEYBOARD MAP</span>
            <h2 id="keyboard-modal-title">为双手设计的键位</h2>
          </div>
          <button
            type="button"
            className="modal-close"
            aria-label="关闭键位说明"
            onClick={onClose}
            autoFocus
          >
            <X size={19} />
          </button>
        </header>

        <p className="modal-lead">
          上下两排键位自然衔接，当前覆盖 <strong>{fullRange}</strong> 的三个八度。白键落在字母与标点符号上，高音区黑键落在上方的数字与符号行，低音区黑键落在中间的 S D G H J 键位上，双手自然衔接无需交叉。
        </p>

        <div className="key-diagram" aria-label="电脑键盘键位示意图">
          {KEY_MAP_ROWS.map((row) => (
            <div key={row.id} className={`diagram-row diagram-row-${row.id}`}>
              <div className="diagram-caption">
                <span>{row.caption}</span>
                <span>{row.id === 'upper' ? upperRange : lowerRange}</span>
              </div>
              <div className="diagram-board">
                <div className="diagram-whites">
                  {row.whites.map((label) => (
                    <div key={label} className="diagram-white">
                      <span>{label}</span>
                    </div>
                  ))}
                </div>
                {row.blacks.map((black) => (
                  <div
                    key={black.label}
                    className="diagram-black"
                    style={{
                      left: `calc(${(black.boundary / row.whites.length) * 100}% - ${(0.62 / row.whites.length) * 50}%)`,
                      width: `${(0.62 / row.whites.length) * 100}%`,
                    }}
                  >
                    <span>{black.label}</span>
                  </div>
                ))}
              </div>
            </div>
          ))}
        </div>

        <div className="shortcut-grid">
          <div className="shortcut-item">
            <span className="shortcut-keys">
              <kbd>Space</kbd>
            </span>
            <div>
              <strong>延音踏板</strong>
              <span>按住让所有琴音自然延续，或点击踏板锁存</span>
            </div>
          </div>
          <div className="shortcut-item">
            <span className="shortcut-keys">
              <kbd>Shift</kbd>
            </span>
            <div>
              <strong>柔音踏板</strong>
              <span>左右 Shift 均可按住，让音色更轻柔温暖</span>
            </div>
          </div>
          <div className="shortcut-item">
            <span className="shortcut-keys">
              <kbd>←</kbd>
              <kbd>→</kbd>
            </span>
            <div>
              <strong>切换八度</strong>
              <span>整体移调，配合顶部 88 键导航覆盖全音域</span>
            </div>
          </div>
          <div className="shortcut-item">
            <span className="shortcut-keys">
              <kbd>`</kbd>
              <kbd>Alt+M</kbd>
            </span>
            <div>
              <strong>启停节拍器</strong>
              <span>避开弹奏热区，练习时随时切换节拍</span>
            </div>
          </div>
        </div>

        <div className="modal-note">
          <Keyboard size={17} />
          <p>
            鼠标或触屏点击琴键时，越靠近琴键前端力度越饱满。支持多指同时按下和弦与直接滑动刮奏；顶部 88 键缩略导航条可随时跳转或缩放音域。
          </p>
        </div>

        <footer className="modal-footer">
          <span>采样音源：Salamander Grand Piano · Alexander Holm · CC BY 3.0</span>
          <button type="button" className="primary-button" onClick={onClose}>
            开始演奏
          </button>
        </footer>
      </section>
    </div>
  );
}

interface RecordingsModalProps {
  takes: Take[];
  maxTakes: number;
  playingTakeId: string | null;
  takePlaying: boolean;
  takePositionMs: number;
  takeDurationMs: number;
  onClose: () => void;
  onPlayOrToggleTake: (take: Take) => void;
  onSeekTake: (ratio: number) => void;
  onRenameTake: (takeId: string, nextName: string) => void;
  onExportTake: (take: Take) => void;
  onDeleteTake: (take: Take) => void;
}

function formatTakeDate(timestamp: number): string {
  return new Intl.DateTimeFormat('zh-CN', {
    month: 'short',
    day: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  }).format(new Date(timestamp));
}

export function RecordingsModal({
  takes,
  maxTakes,
  playingTakeId,
  takePlaying,
  takePositionMs,
  takeDurationMs,
  onClose,
  onPlayOrToggleTake,
  onSeekTake,
  onRenameTake,
  onExportTake,
  onDeleteTake,
}: RecordingsModalProps) {
  const dialogRef = useRef<HTMLElement>(null);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [nameDraft, setNameDraft] = useState('');

  useModalDialog(onClose, dialogRef);

  const beginRename = (take: Take) => {
    setEditingId(take.id);
    setNameDraft(take.name);
  };

  const commitRename = (takeId: string) => {
    const trimmed = nameDraft.trim();
    if (trimmed) {
      onRenameTake(takeId, trimmed);
    }
    setEditingId(null);
  };

  return (
    <div
      className="modal-backdrop"
      role="presentation"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) onClose();
      }}
    >
      <section
        ref={dialogRef}
        className="modal-card recordings-modal"
        role="dialog"
        aria-modal="true"
        aria-labelledby="recordings-modal-title"
      >
        <header className="modal-header">
          <div>
            <span className="eyebrow">
              YOUR TAKES · {takes.length} / {maxTakes}
            </span>
            <h2 id="recordings-modal-title">录音手记</h2>
          </div>
          <button
            type="button"
            className="modal-close"
            aria-label="关闭录音列表"
            onClick={onClose}
            autoFocus
          >
            <X size={19} />
          </button>
        </header>

        {takes.length >= maxTakes && (
          <p className="take-cap-notice">
            已达本地存储上限（{maxTakes} 条），录制新曲目时将自动替换最早一条；建议先导出重要录音为 MIDI。
          </p>
        )}

        {takes.length === 0 ? (
          <div className="empty-recordings">
            <div className="empty-record-icon">
              <span />
            </div>
            <h3>这里还没有录音</h3>
            <p>回到演奏台，点击录音按钮，留下你的第一段即兴。</p>
            <button type="button" className="primary-button" onClick={onClose}>
              去演奏
            </button>
          </div>
        ) : (
          <div className="take-list">
            {takes.map((take, index) => {
              const isActive = playingTakeId === take.id;
              const isTakePlaying = isActive && takePlaying;
              const isEditing = editingId === take.id;
              const progress =
                isActive && takeDurationMs > 0
                  ? clamp(takePositionMs / takeDurationMs, 0, 1)
                  : 0;

              return (
                <article key={take.id} className={`take-row${isActive ? ' is-playing' : ''}`}>
                  <div className="take-row-main">
                    <div className="take-index">{String(takes.length - index).padStart(2, '0')}</div>
                    <div className="take-info">
                      {isEditing ? (
                        <div className="take-rename-form">
                          <input
                            type="text"
                            className="take-rename-input"
                            value={nameDraft}
                            maxLength={40}
                            aria-label="重命名录音"
                            autoFocus
                            onChange={(event) => setNameDraft(event.target.value)}
                            onBlur={() => commitRename(take.id)}
                            onKeyDown={(event) => {
                              if (event.key === 'Enter') {
                                event.preventDefault();
                                commitRename(take.id);
                              } else if (event.key === 'Escape') {
                                event.preventDefault();
                                event.stopPropagation();
                                setEditingId(null);
                              }
                            }}
                          />
                          <button
                            type="button"
                            className="round-action"
                            aria-label="保存名称"
                            onMouseDown={(event) => event.preventDefault()}
                            onClick={() => commitRename(take.id)}
                          >
                            <Check size={14} />
                          </button>
                        </div>
                      ) : (
                        <div className="take-title-line">
                          <strong
                            title="双击重命名"
                            onDoubleClick={() => beginRename(take)}
                          >
                            {take.name}
                          </strong>
                          <button
                            type="button"
                            className="take-edit-btn"
                            aria-label={`重命名${take.name}`}
                            title="重命名"
                            onClick={() => beginRename(take)}
                          >
                            <Pencil size={12} />
                          </button>
                        </div>
                      )}
                      <span>
                        {formatTakeDate(take.createdAt)} · {take.noteCount} 个音符
                        <span className="take-duration-inline">
                          {' '}· {formatShortClock(take.durationMs)}
                        </span>
                      </span>
                    </div>
                    <div className="take-duration">
                      <Clock size={13} />
                      {isActive
                        ? `${formatShortClock(takePositionMs)} / ${formatShortClock(takeDurationMs)}`
                        : formatShortClock(take.durationMs)}
                    </div>
                    <div className="take-actions">
                      <button
                        type="button"
                        className="round-action round-action-primary"
                        aria-label={
                          isTakePlaying
                            ? `暂停回放${take.name}`
                            : isActive
                              ? `继续回放${take.name}`
                              : `回放${take.name}`
                        }
                        onClick={() => onPlayOrToggleTake(take)}
                      >
                        {isTakePlaying ? (
                          <Pause size={15} fill="currentColor" />
                        ) : (
                          <Play size={15} fill="currentColor" />
                        )}
                      </button>
                      <button
                        type="button"
                        className="round-action"
                        aria-label={`导出${take.name}为 MIDI`}
                        onClick={() => onExportTake(take)}
                      >
                        <Download size={15} />
                      </button>
                      <button
                        type="button"
                        className="round-action round-action-danger"
                        aria-label={`删除${take.name}`}
                        onClick={() => onDeleteTake(take)}
                      >
                        <Trash2 size={15} />
                      </button>
                    </div>
                  </div>

                  {isActive && (
                    <div
                      className="seek-bar modal-take-seek"
                      role="slider"
                      tabIndex={0}
                      aria-label={`${take.name} 播放进度`}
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
                </article>
              );
            })}
          </div>
        )}

        <footer className="modal-footer modal-footer-muted">
          <span>录音保存在此浏览器中，导出文件兼容常见 DAW 与 MIDI 播放器。</span>
          <span>NOCTURNE STUDIO</span>
        </footer>
      </section>
    </div>
  );
}
