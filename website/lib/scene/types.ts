// types.ts: what the scene hands to the section components. `renderVals()` builds it on every change; the
// type is inferred from it, so adding a key there makes it available to the sections, and a section that
// reads a key the scene no longer has fails to type-check.
import type { KeelScene } from './keel-scene';

export type SceneVals = ReturnType<KeelScene['renderVals']>;
