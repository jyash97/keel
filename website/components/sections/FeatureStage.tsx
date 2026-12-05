// FeatureStage.tsx: the two pinned parts of the features "voyage" on wide screens (app/features.css hides both on
// phones and with Reduce motion, where every feature shows its own illustration instead).
//
// - FeatureRail: the course on the left. A dotted line with one waypoint per feature (links to each feature),
//   the stretch already sailed drawn solid, and Keel's mark that sails down it with the scroll (`--fx-at`, written
//   by lib/voyage.ts: 0 at the start, 1 at the first feature...).
// - FeatureStage: the Mac on the right. Its wallpaper (which darkens for the night of Walk away and warms when memory
//   runs out), the menu bar and the Keel panel's frame, header, tabs and footer, shared by every feature. Each
//   feature's illustration (FeatureMockups.tsx) is laid exactly over it and crossfades in when its text reaches the
//   middle of the screen.
//   `data-ch` is the feature on it (the first until lib/voyage.ts runs).
import { KeelLogo } from '@/components/KeelLogo';
import { features } from '@/lib/content/features';
import { MenuBar, PanelFoot, PanelHead, PanelTabBar } from './FeaturePanel';

export function FeatureRail() {
  return (
    <nav className="fx-rail" aria-label="Features" data-fx-rail>
      <div className="fx-rail-in">
        <i className="fx-course" />
        <i className="fx-sailed" />
        <i className="fx-harbour" />
        <ol>
          {features.map((f) => (
            <li key={f.id}>
              <a href={`#feature-${f.id}`} className="fx-way">
                <i className="fx-buoy" />
                <span>{f.label}</span>
              </a>
            </li>
          ))}
        </ol>
        {/* The boat: Keel's mark, its keel pointing down the course. */}
        <span className="fx-boat">
          <KeelLogo size={24} />
        </span>
      </div>
    </nav>
  );
}

export function FeatureStage() {
  return (
    <div className="fx-stage" aria-hidden="true" data-fx-stage data-ch={features[0].id}>
      <i className="fxs fx-layer fx-night" />
      <i className="fxs fx-layer fx-heat" />
      <MenuBar />
      <div className="app fx-frame">
        <PanelHead />
        <PanelTabBar />
        <span className="fx-flex" />
        <PanelFoot />
      </div>
    </div>
  );
}
