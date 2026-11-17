// PanelTabs.tsx: the tab bar at the top of the Keel panel, as drawn in the mock panels (Features) and in the
// scroll story's panel. `size="sm"` is the smaller version the story uses. Decorative, like the panels it sits in.
import type { CSSProperties } from 'react';

export type PanelTab = 'now' | 'memory' | 'cleanup' | 'skills';

const tabs: { id: PanelTab; label: string }[] = [
  { id: 'now', label: 'Now' },
  { id: 'memory', label: 'Memory' },
  { id: 'cleanup', label: 'Cleanup' },
  { id: 'skills', label: 'Skills' },
];

const sizes = {
  md: { margin: '12px 16px 0', fontSize: '12px', padding: '5px 0' },
  sm: { margin: '0 10px 10px', fontSize: '11px', padding: '4px 0' },
};

export function PanelTabs({ active, size = 'md' }: { active: PanelTab; size?: 'md' | 'sm' }) {
  const s = sizes[size];
  const bar: CSSProperties = {
    margin: s.margin,
    padding: '2px',
    borderRadius: '9px',
    background: 'var(--a-raise)',
    display: 'flex',
    gap: '2px',
    fontSize: s.fontSize,
    fontWeight: '500',
    color: 'var(--a-text2)',
  };
  const on: CSSProperties = {
    borderRadius: '7px',
    background: 'var(--a-segOn)',
    color: 'var(--a-text)',
    boxShadow: '0 1px 2px rgba(0,0,0,0.2)',
  };
  return (
    <div style={bar}>
      {tabs.map((t) => (
        <span
          key={t.id}
          style={{ flex: '1', textAlign: 'center', padding: s.padding, ...(t.id === active ? on : null) }}
        >
          {t.label}
        </span>
      ))}
    </div>
  );
}
