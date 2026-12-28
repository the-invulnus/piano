export interface PhysicalBinding {
  code: string;
  label: string;
  offset: number;
  isBlack: boolean;
  row: 'upper' | 'lower';
}

export interface MapRowBlack {
  label: string;
  boundary: number;
}

export interface MapRow {
  id: 'upper' | 'lower';
  caption: string;
  whites: string[];
  blacks: MapRowBlack[];
}

export const KEY_BINDINGS: PhysicalBinding[] = [
  { code: 'KeyZ', label: 'Z', offset: 0, isBlack: false, row: 'lower' },
  { code: 'KeyX', label: 'X', offset: 2, isBlack: false, row: 'lower' },
  { code: 'KeyC', label: 'C', offset: 4, isBlack: false, row: 'lower' },
  { code: 'KeyV', label: 'V', offset: 5, isBlack: false, row: 'lower' },
  { code: 'KeyB', label: 'B', offset: 7, isBlack: false, row: 'lower' },
  { code: 'KeyN', label: 'N', offset: 9, isBlack: false, row: 'lower' },
  { code: 'KeyM', label: 'M', offset: 11, isBlack: false, row: 'lower' },
  { code: 'KeyS', label: 'S', offset: 1, isBlack: true, row: 'lower' },
  { code: 'KeyD', label: 'D', offset: 3, isBlack: true, row: 'lower' },
  { code: 'KeyG', label: 'G', offset: 6, isBlack: true, row: 'lower' },
  { code: 'KeyH', label: 'H', offset: 8, isBlack: true, row: 'lower' },
  { code: 'KeyJ', label: 'J', offset: 10, isBlack: true, row: 'lower' },

  { code: 'KeyQ', label: 'Q', offset: 12, isBlack: false, row: 'upper' },
  { code: 'KeyW', label: 'W', offset: 14, isBlack: false, row: 'upper' },
  { code: 'KeyE', label: 'E', offset: 16, isBlack: false, row: 'upper' },
  { code: 'KeyR', label: 'R', offset: 17, isBlack: false, row: 'upper' },
  { code: 'KeyT', label: 'T', offset: 19, isBlack: false, row: 'upper' },
  { code: 'KeyY', label: 'Y', offset: 21, isBlack: false, row: 'upper' },
  { code: 'KeyU', label: 'U', offset: 23, isBlack: false, row: 'upper' },
  { code: 'KeyI', label: 'I', offset: 24, isBlack: false, row: 'upper' },
  { code: 'KeyO', label: 'O', offset: 26, isBlack: false, row: 'upper' },
  { code: 'KeyP', label: 'P', offset: 28, isBlack: false, row: 'upper' },
  { code: 'BracketLeft', label: '[', offset: 29, isBlack: false, row: 'upper' },
  { code: 'BracketRight', label: ']', offset: 31, isBlack: false, row: 'upper' },
  { code: 'Backslash', label: '\\', offset: 33, isBlack: false, row: 'upper' },
  { code: 'Digit2', label: '2', offset: 13, isBlack: true, row: 'upper' },
  { code: 'Digit3', label: '3', offset: 15, isBlack: true, row: 'upper' },
  { code: 'Digit5', label: '5', offset: 18, isBlack: true, row: 'upper' },
  { code: 'Digit6', label: '6', offset: 20, isBlack: true, row: 'upper' },
  { code: 'Digit7', label: '7', offset: 22, isBlack: true, row: 'upper' },
  { code: 'Digit9', label: '9', offset: 25, isBlack: true, row: 'upper' },
  { code: 'Digit0', label: '0', offset: 27, isBlack: true, row: 'upper' },
  { code: 'Minus', label: '-', offset: 30, isBlack: true, row: 'upper' },
  { code: 'Equal', label: '=', offset: 32, isBlack: true, row: 'upper' },
];

export const KEY_MAP_ROWS: MapRow[] = [
  {
    id: 'upper',
    caption: '高音区 · 右手',
    whites: ['Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P', '[', ']', '\\'],
    blacks: [
      { label: '2', boundary: 1 },
      { label: '3', boundary: 2 },
      { label: '5', boundary: 4 },
      { label: '6', boundary: 5 },
      { label: '7', boundary: 6 },
      { label: '9', boundary: 8 },
      { label: '0', boundary: 9 },
      { label: '-', boundary: 11 },
      { label: '=', boundary: 12 },
    ],
  },
  {
    id: 'lower',
    caption: '低音区 · 左手',
    whites: ['Z', 'X', 'C', 'V', 'B', 'N', 'M'],
    blacks: [
      { label: 'S', boundary: 1 },
      { label: 'D', boundary: 2 },
      { label: 'G', boundary: 4 },
      { label: 'H', boundary: 5 },
      { label: 'J', boundary: 6 },
    ],
  },
];

export const KEYBOARD_BASE_MIDI = 48;
export const MIN_OCTAVE_SHIFT = -2;
export const MAX_OCTAVE_SHIFT = 2;

export function buildKeyMap(octaveShift: number): Map<string, PhysicalBinding & { midi: number }> {
  const baseMidi = KEYBOARD_BASE_MIDI + octaveShift * 12;
  return new Map(
    KEY_BINDINGS.map((binding) => [
      binding.code,
      {
        ...binding,
        midi: baseMidi + binding.offset,
      },
    ]),
  );
}
