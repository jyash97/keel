// Features.tsx: what Keel does, feature by feature: the next leg of the voyage after the scroll story.
//
// On wide screens it is a pinned stage (FeatureStage.tsx): the Keel panel stays put on the right while each
// feature's text scrolls past on the left, and the panel acts out that feature (FeatureMockups.tsx) by itself once
// its text reaches the middle of the screen; a course with a small boat on the left shows where you are. On phones
// each feature shows its own illustration, which plays its story once when it comes into view (with Reduce motion
// it is simply drawn at rest). The one script, <FeatureVoyage /> (lib/voyage.ts), only says when a story plays;
// app/features.css times and draws every state.
//
// The text is in lib/content/features.ts and the illustrations in ./FeatureMockups.tsx. To add a feature, add an
// entry there, an illustration there, one line to `mockups` below and its time to the menu bar clock (FeaturePanel).
import type { ReactNode } from 'react';
import { FeatureBlock } from '@/components/FeatureBlock';
import { FeatureVoyage } from '@/components/FeatureVoyage';
import { features, type FeatureId } from '@/lib/content/features';
import { vars } from './FeaturePanel';
import { FeatureRail, FeatureStage } from './FeatureStage';
import {
  AccountsMockup,
  AwakeMockup,
  CleanupMockup,
  LimitsMockup,
  MemoryMockup,
  NeedsYouMockup,
  SkillsMockup,
} from './FeatureMockups';

const mockups: Record<FeatureId, ReactNode> = {
  limits: <LimitsMockup />,
  accounts: <AccountsMockup />,
  needsYou: <NeedsYouMockup />,
  memory: <MemoryMockup />,
  awake: <AwakeMockup />,
  cleanup: <CleanupMockup />,
  skills: <SkillsMockup />,
};

/** The panel tab each illustration is on, when it is not Now (0): the stage's tab pill slides to it. */
const tabs: Partial<Record<FeatureId, number>> = { cleanup: 2, skills: 3 };

export function Features() {
  return (
    <section id="features" className="fx" aria-labelledby="features-title">
      {/* --fx-rows: the intro and one row per feature (the pinned parts span them all). */}
      <div className="fx-voyage" data-fx-voyage style={vars({ '--fx-rows': features.length + 1 })}>
        <div className="fx-intro" data-fx-row>
          <p className="eyebrow">What Keel does</p>
          <h2 id="features-title" className="fx-h2">
            Quiet until it matters.
          </h2>
          <p className="fx-intro-p">
            Seven jobs, in the order they come up. Keel stays grey while all is well. Colour appears only when it means
            something, and always with words: green is fine, amber needs a look, red needs action.
          </p>
        </div>
        <FeatureRail />
        <FeatureStage />
        {features.map((f, i) => (
          <FeatureBlock
            key={f.id}
            id={f.id}
            eyebrow={f.label}
            index={i}
            total={features.length}
            title={f.title}
            body={f.body}
            specs={f.specs}
            mockupLabel={f.mockupLabel}
            analyticsSection={`feature_${f.id}`}
            tab={tabs[f.id]}
          >
            {mockups[f.id]}
          </FeatureBlock>
        ))}
      </div>
      <FeatureVoyage />
    </section>
  );
}
