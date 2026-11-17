// MemoryViewModel+Docker.swift
// Layer: Features. The Docker section of the Memory tab: display values for the VM row and the
// container rows, and the stop intent with its confirm card.
// The section exists only while Docker is available (AppModel.docker is nil otherwise).
// Containers are never part of "Stop all" for left-running processes, and there is no bulk stop.
import Foundation
import KeelCore

extension MemoryViewModel {

    // MARK: - Section

    var dockerSection: DockerSectionModel? {
        guard let snapshot = app.docker else { return nil }
        let now = Date()

        let count = snapshot.containers.count + snapshot.hiddenCount
        var trailing = count == 1 ? "1 container" : "\(count) containers"
        // A reading older than a minute and a half is from an earlier visit to this tab.
        let isStale = now.timeIntervalSince(snapshot.fetchedAt) > 90
        if isStale {
            trailing += " · as of \(Fmt.relative(from: snapshot.fetchedAt, now: now))"
        }

        var vmRow: DockerVMRowModel?
        let vmBytes = report.dockerVmBytes
        if vmBytes > 0 {
            vmRow = DockerVMRowModel(title: "Docker's virtual machine", sizeText: Fmt.bytes(vmBytes),
                                     caption: "Every container runs inside it, so its memory is shared.")
        }
        return DockerSectionModel(
            title: "Docker", trailing: trailing, vmRow: vmRow,
            rows: snapshot.containers.map { containerRow($0) },
            moreText: snapshot.hiddenCount > 0 ? "and \(snapshot.hiddenCount) more" : nil,
            emptyText: "No containers running.", isStale: isStale)
    }

    private func containerRow(_ c: DockerContainer) -> ContainerRowModel {
        var tags: [ContainerTag] = []
        var reasons: [String] = []
        if c.isOrphaned {
            tags.append(ContainerTag(text: "Folder gone", tone: .warn))
            reasons.append(DockerParser.orphanReason(workingDir: c.composeWorkingDir))
        }
        if c.isIdle {
            tags.append(ContainerTag(text: "Quiet", tone: .neutral))
            reasons.append(DockerParser.idleReason(seconds: c.idleSeconds))
        }
        let cpu = c.cpuPercent.map { String(format: "CPU %.1f%%", $0) } ?? "CPU no data"
        return ContainerRowModel(
            id: c.id, name: c.name, imageText: c.image,
            memoryText: c.memoryBytes.map { Fmt.bytes($0) } ?? "no data",
            cpuText: cpu, uptimeText: c.uptimeText,
            projectText: c.composeProject.map { "Compose: \($0)" } ?? "Standalone",
            tags: tags, reasonLines: reasons,
            stopHelp: "Stop \(c.name) (container \(c.id))")
    }

    // MARK: - Stop one container

    /// The stop icon on a container row: a confirm card first, nothing runs before it.
    func requestStopContainer(id: String) {
        guard let c = app.docker?.containers.first(where: { $0.id == id }) else { return }
        let memory = c.memoryBytes.map { Fmt.bytes($0) }
        let name = c.name
        let containerId = c.id
        // One plain question with the amount in it; the exact command is under Details.
        app.requestConfirm(ConfirmRequest(
            title: memory.map { "Stop \(name), using \($0)?" } ?? "Stop \(name)?",
            message: "The container is stopped, not removed. You can start it again from Docker.",
            details: ConfirmRequest.listDetails(["\(memory ?? "memory unknown") \u{00B7} \(name) \u{00B7} \(c.image)"],
                                                extra: ["Keel runs docker stop \(name); docker start \(name) brings it back."]),
            confirmLabel: "Stop \(name) \u{00B7} \(memory ?? "memory unknown")",
            onConfirm: { [app = self.app] in app.stopContainer(id: containerId, name: name) },
            isDestructive: true))
    }
}
