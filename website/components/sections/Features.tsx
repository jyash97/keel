// Features.tsx: what Keel does, feature by feature, each with a small illustration of the panel.
// The text is in lib/content/features.ts and the illustrations in ./FeatureMockups.tsx. To add a feature,
// add an entry there, an illustration there, and one line to `mockups` below.
import type { ReactNode } from 'react';
import { FeatureBlock } from '@/components/FeatureBlock';
import { features, type FeatureId } from '@/lib/content/features';
import { AwakeMockup, CleanupMockup, LimitsMockup, MemoryMockup, NeedsYouMockup, SkillsMockup } from './FeatureMockups';

const mockups: Record<FeatureId, ReactNode> = {
  limits: <LimitsMockup />,
  needsYou: <NeedsYouMockup />,
  memory: <MemoryMockup />,
  awake: <AwakeMockup />,
  cleanup: <CleanupMockup />,
  skills: <SkillsMockup />,
};

export function Features() {
  return (
    <section id="features" style={{ maxWidth: '1200px', margin: '0 auto', padding: '128px 24px 40px' }}>
      <p className="eyebrow">What Keel does</p>
      <h2
        style={{
          margin: '0',
          fontSize: '52px',
          lineHeight: '1.02',
          fontWeight: '600',
          letterSpacing: '-0.035em',
          maxWidth: '760px',
        }}
      >
        Quiet until it matters.
      </h2>
      <p style={{ margin: '20px 0 0', fontSize: '18px', color: 'var(--text2)', maxWidth: '600px' }}>
        Six jobs, in the order they come up: your limits, who needs you, memory, walking away, cleanup and skills. Keel
        stays grey while everything is fine. Colour shows up only when it means something, and always with words: green
        is fine, amber needs a look, red needs action.
      </p>
      {features.map((f, i) => (
        <FeatureBlock
          key={f.id}
          eyebrow={f.label}
          index={i}
          total={features.length}
          title={f.title}
          body={f.body}
          specs={f.specs}
          mockupLabel={f.mockupLabel}
        >
          {mockups[f.id]}
        </FeatureBlock>
      ))}
    </section>
  );
}
