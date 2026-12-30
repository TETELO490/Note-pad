import { Delete } from 'lucide-react';
import { useEffect } from 'react';
import type { PinLength } from '../types';

interface PinPadProps {
  value: string;
  length: PinLength;
  onChange: (next: string) => void;
  onComplete?: (pin: string) => void;
  error?: string | null;
  theme?: 'light' | 'dark';
  disabled?: boolean;
  label?: string;
}

const KEYS = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '', '0', 'back'];

export function PinPad({
  value,
  length,
  onChange,
  onComplete,
  error,
  theme = 'dark',
  disabled = false,
  label,
}: PinPadProps) {
  useEffect(() => {
    if (disabled) return;
    const handleKeyDown = (e: KeyboardEvent) => {
      const target = e.target as HTMLElement | null;
      if (
        target &&
        (target.tagName === 'INPUT' ||
          target.tagName === 'TEXTAREA' ||
          target.isContentEditable)
      ) {
        return;
      }

      if (/^\d$/.test(e.key)) {
        e.preventDefault();
        if (value.length < length) {
          const next = value + e.key;
          onChange(next);
          if (next.length === length && onComplete) {
            onComplete(next);
          }
        }
      } else if (e.key === 'Backspace') {
        e.preventDefault();
        if (value.length > 0) {
          onChange(value.slice(0, -1));
        }
      }
    };
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [value, length, onChange, onComplete, disabled]);

  const handleDigit = (digit: string) => {
    if (disabled || value.length >= length) return;
    const next = value + digit;
    onChange(next);
    if (next.length === length && onComplete) {
      onComplete(next);
    }
  };

  const handleBack = () => {
    if (disabled || value.length === 0) return;
    onChange(value.slice(0, -1));
  };

  const isDark = theme === 'dark';

  return (
    <div className="flex flex-col items-center w-full select-none">
      {label && (
        <p
          className={`text-sm mb-4 ${
            isDark ? 'text-slate-400' : 'text-stone-600'
          }`}
        >
          {label}
        </p>
      )}

      {/* Masked digit indicators */}
      <div
        className="flex items-center justify-center gap-3 mb-2"
        role="status"
        aria-label={`${value.length} of ${length} digits entered`}
      >
        {Array.from({ length }).map((_, idx) => {
          const filled = idx < value.length;
          return (
            <div
              key={idx}
              className={`w-10 h-12 rounded-lg border flex items-center justify-center transition-colors duration-150 ${
                error
                  ? isDark
                    ? 'border-red-500/70 bg-red-500/10'
                    : 'border-red-500 bg-red-50'
                  : filled
                    ? isDark
                      ? 'border-blue-500 bg-[#1B212D]'
                      : 'border-stone-900 bg-stone-100'
                    : isDark
                      ? 'border-[#2A3140] bg-[#13171F]'
                      : 'border-stone-300 bg-white'
              }`}
            >
              <span
                className={`w-2.5 h-2.5 rounded-full transition-transform duration-150 ${
                  filled
                    ? isDark
                      ? 'bg-slate-100 scale-100'
                      : 'bg-stone-900 scale-100'
                    : 'scale-0'
                }`}
              />
            </div>
          );
        })}
      </div>

      <div className="h-5 mb-4 flex items-center justify-center">
        {error && (
          <p className="text-xs text-red-500 font-medium" role="alert">
            {error}
          </p>
        )}
      </div>

      {/* Keypad */}
      <div className="grid grid-cols-3 gap-2.5 w-full max-w-[264px]">
        {KEYS.map((key, idx) => {
          if (key === '') {
            return <div key={`empty-${idx}`} />;
          }
          if (key === 'back') {
            return (
              <button
                key="back"
                type="button"
                onClick={handleBack}
                disabled={disabled || value.length === 0}
                aria-label="Delete last digit"
                className={`h-14 rounded-xl flex items-center justify-center transition-colors duration-150 focus-visible:outline-none focus-visible:ring-2 ${
                  isDark
                    ? 'text-slate-300 hover:bg-[#1E2430] active:bg-[#272E3D] disabled:opacity-30 focus-visible:ring-blue-500'
                    : 'text-stone-700 hover:bg-stone-200/70 active:bg-stone-200 disabled:opacity-30 focus-visible:ring-stone-800'
                }`}
              >
                <Delete className="w-5 h-5" />
              </button>
            );
          }

          return (
            <button
              key={key}
              type="button"
              onClick={() => handleDigit(key)}
              disabled={disabled}
              className={`h-14 rounded-xl border font-mono text-xl font-medium tabular-nums transition-colors duration-150 focus-visible:outline-none focus-visible:ring-2 ${
                isDark
                  ? 'border-[#262B36] bg-[#161920] text-slate-100 hover:bg-[#1D222C] active:bg-[#252C38] focus-visible:ring-blue-500'
                  : 'border-stone-200 bg-white text-stone-900 hover:bg-stone-100 active:bg-stone-200/80 focus-visible:ring-stone-800'
              }`}
            >
              {key}
            </button>
          );
        })}
      </div>
    </div>
  );
}
