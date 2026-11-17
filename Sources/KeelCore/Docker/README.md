# Docker (KeelCore side)

This folder is the engine of the **Docker** section on the Memory tab: which containers run, how much
memory and CPU each uses, which look abandoned or idle, and a safe way to stop one. It has no UI; the
rows are built in `Sources/Keel/Memory/` (`MemoryViewModel+Docker`, `DockerRowViews`, `AppModel+Docker`;
read that README for the screen and for when Docker is read). Docker is deliberately a section of the
Memory tab and not a tab of its own.

**Flow:** how the data moves, step by step: [Docker](../../../docs/flows/docker.md).

Written for a senior React/TypeScript developer who is new to Swift. No file here imports SwiftUI or
AppKit.

## What, why, how

**What the user sees.** On the Memory tab, only when a local Docker engine is already running:
a "Docker VM" row (the memory of the virtual machine the containers live in, from the process scan),
then one row per running container: name, image, memory, CPU, uptime, "Compose: <project>" or
"Standalone", an **Orphaned** tag when its compose folder is gone, an **Idle** tag when its CPU stayed
under 1 % for the idle threshold, and a stop icon. States of the section: not drawn at all (no
Docker, remote engine, engine not running, or the Memory tab not open), "No containers running.",
a list, and a list with "as of 3 min ago" when the last reading is older than 90 seconds.

**Why.** Containers hold gigabytes and are easy to forget, and Docker Desktop shows them only
inside its own window. Decisions from `docs/DECISIONS.md`:

- *Docker: read-only, local engine only, never wakes a stopped engine, containers stopped one at a
  time and never in "Clean up all".* Everything below enforces it.
- *No cloud / metadata only*: only container names, images, memory, CPU and two compose labels are
  kept. Never logs, environment variables or file contents.
- *Stable row order*: compose projects first by name, then standalone containers by name, never by
  memory.

**How (disk and sockets to the screen).**

```
AppModel.tick (workQueue) hands one block to dockerQueue, only if all are true:
   panel open + Memory tab selected + Settings closed + last reading >= 30 s old
   + the process scan already found a container VM process (ProcessReport.dockerVmBytes > 0)
        |
DockerService.fetch(now:vmRunning:)
   1. locateCLI()          /usr/local/bin, /opt/homebrew/bin, ~/.docker/bin, Docker.app, ~/.orbstack/bin
   2. localSocketPath()    DOCKER_HOST, else DOCKER_CONTEXT / ~/.docker/config.json currentContext
                           + ~/.docker/contexts/meta/*/meta.json, else /var/run/docker.sock.
                           Anything that is not a unix socket (tcp://, ssh://, unknown context) -> nil
   3. socketAccepts(path)  a non-blocking connect() that sends nothing; ENOENT / ECONNREFUSED = no
   4. docker ps    --format '{{json .}}'                 4 s timeout   -> DockerParser.parsePS
   5. docker stats --no-stream --format '{{json .}}'     4 s timeout   -> DockerParser.parseStats
   6. DockerParser.containers(ps, stats, mayExist)   running only, joined by id or name, max 50
        |  DockerFetchResult: .unavailable | .timedOut | .ok(DockerSnapshot)
        v
DockerIdleTracker.update(...)    first-quiet date per container id (on dockerQueue)
        v  DispatchQueue.main.async
AppModel.docker (@Published DockerSnapshot?) -> MemoryViewModel.dockerSection -> MemoryView
```

In React terms: `DockerService` is a `fetch` wrapper that refuses to run unless four preconditions
hold, `DockerParser` is the response normaliser (like a `zod` transform), and `DockerIdleTracker` is
a tiny reducer that keeps one timestamp per id in a `useRef`.

## Files in reading order

| File | What it is |
| --- | --- |
| `DockerModels.swift` | `DockerContainer` (id, name, image, uptime, compose project and folder, memory, CPU, `isOrphaned`, `idleSeconds`, `isIdle`), `DockerSnapshot` (at most 50 containers, `hiddenCount`, `fetchedAt`, `statsComplete`), `DockerFetchResult`, `DockerStopResult` (`stopped`, `changed`, `failed`). |
| `DockerParser.swift` | Pure text work: the places `docker` may be (`cliCandidates`), whether the engine is local (`isLocalEngine`, `currentContext`, `contextHost`, `socketPath(fromUnixURL:)`), `isContainerId` (12 to 64 lowercase hex characters, checked before an id reaches a command), `parsePS` / `parseStats` (lines that are JSON objects; warnings are skipped), byte and percent parsing (`9.7MiB`, `0.07%`), compose labels (`labelValue` handles commas inside values), the orphan rule with `isPrivacyGuarded`, `containers(...)` (join, order, cap), the VM process names (`isVMProcess`, `isAppleVirtualMachine`, `isVZController`) and the reason texts. |
| `DockerService.swift` | The only code that runs `docker`. `fetch` (above) and `stop(id:expectedName:)`: id must be hex, engine local, socket accepting, then `docker ps --filter id=<id>` re-checks that the same name is still running, then `docker stop --time 10 <id>` with a 30 s limit. Uses `Shell.run`, so no shell and arguments are an array. |
| `DockerIdleTracker.swift` | Pure value type. A container is idle when its CPU was under 1 % in every reading for the whole threshold. A busy or missing reading clears the clock; with `statsValid` false (`docker stats` failed) the clocks are kept, not reset; ids no longer running are dropped on every update. |

## Details worth knowing

- **Only three commands ever run**: `docker ps`, `docker stats --no-stream`, and after a confirm card
  `docker stop --time 10 <id>`. Never `rm`, `exec`, `logs` or `inspect`. The container is stopped,
  not removed; `docker start <name>` brings it back.
- **Docker VM memory costs no command.** `ReportBuilder` (Memory folder) sums the footprints of the
  processes `isVMProcess` recognises (Docker Desktop's `com.docker.virtualization` / hyperkit,
  `qemu-system-*`, OrbStack, Colima, Lima). With Apple's Virtualization framework the guest memory
  is in the XPC service `com.apple.Virtualization.VirtualMachine`; it is matched by path (the kernel
  cuts names to 31 characters) and added only while a program that runs such a VM is present
  (`isVZController`).
- **"Orphaned"** = the compose working directory is gone *and* its parent folder exists
  (`DockerService.mayExist`). Keel never looks inside Desktop, Documents, Downloads, iCloud Drive,
  `~/Library/CloudStorage` or `/Volumes` (`isPrivacyGuarded`): that would raise a macOS permission
  prompt, and an unplugged drive must not make containers look abandoned.

## Permissions, safety and privacy

- No network from Keel. It talks to the `docker` program you already have, which talks to a local
  socket.
- Never starts or wakes an engine (some `docker` calls start the VM in OrbStack, Colima and Docker
  Desktop's Resource Saver). The two gates are a running VM process and an accepting socket.
- A stop needs the confirm card ("Stop <name>?", with image and memory), a hex id, a re-check of
  id and name, and is one container at a time. Nothing is stopped from a notification.
- Never a remote engine: `DOCKER_HOST` or the active context pointing anywhere but a unix socket
  means `.unavailable` and nothing is run.

## Performance and memory

- At most one reading every 30 seconds, only while the Memory tab is on screen, on `dockerQueue`
  (never on the queue that samples memory), with 4 s per command.
- At most 50 containers are kept, the rest is a count. Idle clocks hold one date per running
  container id.
- The last result is kept while the panel is closed and shown again on the next open.

## Limits and next steps

- "Idle" is sample based: Keel reads Docker only while you look at the Memory tab, so a container is
  idle when its CPU was under 1 % in every reading Keel took, not necessarily every minute between.
- A VM that runs under a name Keel does not know is not counted, and an engine with no recognised VM
  process (a remote-socket forwarder, Podman with an unlisted helper) shows no Docker section.
  A UTM or Tart VM running beside Docker is counted in the VM number while a VZ controller runs.
- Compose projects are recognised by their labels only.
- Checks that need a Mac (OrbStack and Docker Desktop stay stopped): [Manual tests](../../../docs/MANUAL_TESTS.md#docker).

## Tests

`DockerParserTests`, `DockerIdleTrackerTests` and `DockerServiceSafetyTests` in `DockerTests.swift`
(parsing, order, the 50 cap, reasons, remote engines, contexts, socket paths, "nothing is run without
a running engine", guarded folders, "stop refuses anything that is not a container id").

```
swift test --filter DockerParserTests
swift test --filter DockerIdleTrackerTests
swift test --filter DockerServiceSafetyTests
```

Reading and stopping a real engine is not unit tested.
