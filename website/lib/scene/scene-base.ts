// scene-base.ts: the small part of a React class component the scene needs (state, setState and the two
// lifecycle calls), plus a subscription so React can re-render when the state changes (see use-scene.ts).
export type SceneState = Record<string, unknown>;

export class SceneBase {
  state: SceneState = {};
  private listeners = new Set<() => void>();
  private version = 0;

  setState(patch: SceneState): void {
    this.state = { ...this.state, ...patch };
    this.version += 1;
    this.listeners.forEach((listener) => listener());
  }

  subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  };

  getVersion = (): number => this.version;

  componentDidMount(): void {}

  componentWillUnmount(): void {}
}
