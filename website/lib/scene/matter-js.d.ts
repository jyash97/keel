// matter-js ships no types and the scene (ts-nocheck) talks to it through `window.Matter`, so it is declared
// as an untyped module; use-scene.ts imports it dynamically.
declare module 'matter-js';
