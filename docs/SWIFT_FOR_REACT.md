# Swift for React developers

The feature READMEs end with a short "React terms" paragraph that uses this table.

| React / TypeScript | Swift / SwiftUI | In Keel |
| --- | --- | --- |
| Component (function returning JSX) | `struct Foo: View { var body: some View { ... } }` | `NowView`, `Pill`, `ConfirmCard` |
| Props | `let` / `var` properties of the struct, set by the initializer | `MeterRowView(model:)` |
| JSX children (`children`) | `@ViewBuilder` closure | `RowGroup { ... }` |
| Fragment `<>...</>` | `Group { }` or just several views in a `@ViewBuilder` | `NowView.body` |
| Conditional `{cond && <X/>}` | `if cond { X() }` inside a `@ViewBuilder` | `if let card = vm.lidCheckCard { ... }` |
| `list.map(x => <Row/>)` | `ForEach(items) { item in Row(item) }` (items must be `Identifiable`, like a `key`) | `DividedList` |
| `useState` | `@State` (view-local) | `NameSetupCard.name`, `ProcessRowView.showsDetails` |
| Store / external state (Zustand, Redux) | `ObservableObject` class with `@Published` properties | `AppModel` |
| `useSelector(store)` / subscribing | `@ObservedObject var model` (the owner creates it) or `@StateObject` | `PanelView`, `NowView` |
| Created once per mount (`useRef`, `useMemo`) | `@StateObject`, or an object created by the owner and passed in | `StatusItemController` creates `PanelViewModel` on each open; the views observe it with `@ObservedObject` |
| Context / provider | `@EnvironmentObject` (Keel passes models explicitly instead, which is simpler to follow) | – |
| Derived data / selectors | computed property on the view model | `NowViewModel.accounts` |
| Callback props `onClick` | `() -> Void` closure property | `onJump`, `onToggle` |
| Event handler calling the store | intent method on the view model | `vm.requestTrash()` |
| `useEffect(() => ..., [])` | `.onAppear { }`, or start work in a model's `start()` | `AppModel.start()` |
| Cleanup on unmount | `.onDisappear`, `deinit`, `popoverDidClose` | `StatusItemController.popoverDidClose` |
| CSS variables / theme tokens | `enum Tk { static let ... }` | `Tokens.swift` |
| `className` styling | view modifiers chained: `.padding().background()` | all views |
| `style={{...}}` order matters | modifier order matters too (`.padding().background()` ≠ `.background().padding()`) | – |
| `Promise` / `async` | `DispatchQueue.global().async { }` and back with `DispatchQueue.main.async { }` (Keel uses queues, not Swift concurrency) | `AppModel.tick()` |
| `setInterval` | `DispatchSourceTimer` | `AppModel.start()` |
| `interface` / `type` | `struct` (value, copied) / `enum` (with associated values like a tagged union) / `protocol` | `SessionStatus` is a tagged union |
| `T \| undefined` | `T?` (Optional); `if let x = x { }` unwraps | everywhere |
| `try { } catch { }` | `do { try ... } catch { }` | `ClaudeIntegration.connect` |
| `import x from 'y'` | `import KeelCore` (module); files in one target see each other without imports | – |
| `package.json` | `Package.swift` | root |
| `jest` tests | XCTest classes with `func testXxx()` | `Tests/KeelCoreTests` |
| `console.log` | `NSLog("...")` or `print(...)` | – |
| `[weak ref]` for leaks | `[weak self]` in closures stored by something else | timers, queues |

Two differences worth knowing: structs are copied when passed around (like spreading an object), while classes are shared references (like normal JS objects). `AppModel` and the view models are classes on purpose, because they are shared state; models like `Worktree` are structs.
