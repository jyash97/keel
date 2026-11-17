// PanelHeader.tsx: the top row of the Keel panel in the feature illustrations: the mark, the active account's
// colour tag and the memory status. Decorative, like the panel it sits in.
import { KeelLogo } from '@/components/KeelLogo';

/** `memory`: the status on the right; 'normal' unless an illustration shows memory running out. */
export function PanelHeader({ memory = 'normal' }: { memory?: 'normal' | 'veryTight' } = {}) {
  const tight = memory === 'veryTight';
  return (
    <div style={{ display: 'flex', alignItems: 'center', gap: '4px', padding: '12px 12px 0' }}>
      <KeelLogo size={16} style={{ marginLeft: '4px' }} />
      <span style={{ fontSize: '15px', fontWeight: '600', paddingLeft: '2px' }}>Keel</span>{' '}
      <span
        style={{
          marginLeft: '4px',
          display: 'inline-flex',
          alignItems: 'center',
          gap: '6px',
          height: '22px',
          padding: '0 9px',
          borderRadius: '999px',
          background: 'var(--a-raise)',
          fontSize: '12px',
          fontWeight: '500',
        }}
      >
        <span style={{ width: '7px', height: '7px', borderRadius: '999px', background: '#5B9DFF' }}></span>
        Work
      </span>{' '}
      <span style={{ flex: '1' }}></span>{' '}
      <span
        style={{
          display: 'inline-flex',
          alignItems: 'center',
          gap: '6px',
          padding: '0 9px',
          fontSize: '12px',
          color: 'var(--a-text2)',
        }}
      >
        <span
          style={{
            width: '7px',
            height: '7px',
            borderRadius: '999px',
            background: tight ? 'var(--a-crit)' : 'var(--a-good)',
          }}
        ></span>
        {tight ? 'Memory is very tight' : 'Memory is fine'}
      </span>
    </div>
  );
}
