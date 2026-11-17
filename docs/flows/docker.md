# Flow: Docker

```
 AppModel.tick()  (workQueue)   hands one block to `dockerQueue` after the result above was sent out,
                                so a slow `docker` never delays the memory tick
   fetchDockerIfDue(now, idleThreshold, vmRunning)   (dockerQueue) only when ALL are true:
                                   - the panel is open (AppModel.panelOpen)
                                   - the Memory tab is selected and Settings is not showing
                                     (selectedTab / showingSettings → dockerInterestChanged → dockerWatching)
                                   - the last reading is at least 30 s old (120 s while memory is very tight)
                                   - vmRunning: this tick's process scan found a container VM process
                                     (ProcessReport.dockerVmBytes > 0)
        │
        ▼
 DockerService.fetch(now:vmRunning:)   (Services; Shell.run, no shell, 4 s timeout each)
   Keel never starts or wakes an engine, so nothing is run unless ALL are true:
     - vmRunning (above)
     - `docker` is located: /usr/local/bin, /opt/homebrew/bin, ~/.docker/bin, Docker.app, ~/.orbstack/bin
     - localSocketPath(): DOCKER_HOST, DOCKER_CONTEXT / config.json currentContext + context meta.json;
                    anything but a unix socket (or an unknown context) → nil → .unavailable.
                    engineIsLocal() is "path != nil"
     - socketAccepts(path): a non-blocking connect() to that socket succeeds right now (nothing is sent)
   docker ps    --format '{{json .}}'                → DockerParser.parsePS
   docker stats --no-stream --format '{{json .}}'    → DockerParser.parseStats
   DockerParser.containers(ps, stats): running only, compose projects first then standalone, max 50 (+ hidden count)
   orphaned = the compose folder is missing AND its parent exists (DockerService.mayExist); never looks inside
              Desktop / Documents / Downloads / iCloud Drive / CloudStorage or /Volumes (DockerParser.isPrivacyGuarded)
   DockerSnapshot.statsComplete = false when `docker stats` failed
        │
        ▼
 DockerIdleTracker.update()      (pure value type on dockerQueue): first-quiet date per container id;
                                 with statsValid false (stats failed) the clocks are kept, not reset
        │
        ▼ DispatchQueue.main.async
 AppModel.docker (@Published DockerSnapshot?)  → MemoryViewModel.dockerSection → MemoryView / DockerRowViews
```

The last result is kept while the panel is closed and shown again on the next open (with an "as of ..." note when it is older than 90 s). The Docker VM row uses `ProcessReport.dockerVmBytes`, which `ReportBuilder` sums from the VM processes the process scan already lists (`DockerParser.isVMProcess`), so it costs no extra command. With Apple's Virtualization framework the guest memory sits in the XPC service `com.apple.Virtualization.VirtualMachine`; it is added (matched by path, because the kernel cuts process names to 31 characters) only while a program that runs such a VM is present (`DockerParser.isVZController`: Docker Desktop, Colima / Lima, OrbStack, vfkit).

Stopping a container is an intent: `MemoryViewModel.requestStopContainer` → confirm card → `AppModel.stopContainer` → `DockerService.stop` (id checked as hex, `docker ps --filter id=` re-check of id and name, then `docker stop --time 10 <id>`, on `actionQueue`). Containers are never part of "Clean up all" and there is no bulk stop.
