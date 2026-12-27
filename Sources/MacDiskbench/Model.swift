import AppKit
import DiskBenchCore

/// One benchmark of one drive. It keeps its own copy of the drive, so the label
/// on the results stays right when another drive is picked afterwards.
struct Run: Identifiable {
    let id = UUID()
    let drive: Drive
    let sizeMiB: Int
    let repeats: Int
    let started = Date()
    var samples: [String: Sample] = [:]
    var status = "Running"
}

extension Drive {
    var summary: String {
        let size = String(format: "%.0f GB", Double(totalBytes) / 1e9)
        return "\(isExternal ? "External" : "Internal") · \(connection) · \(size) · \(fileSystem)"
    }
}

final class Model: ObservableObject {
    @Published var drives: [Drive] = []
    @Published var selected: Drive?
    @Published var sizeMiB = 1024
    @Published var repeats = 3
    @Published var runs: [Run] = []  // newest first
    @Published var progress = 0.0
    @Published var activity = ""
    @Published private(set) var cancellation: Cancellation?

    private var observers: [NSObjectProtocol] = []

    var isRunning: Bool { cancellation != nil }

    init() {
        refresh()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                     NSWorkspace.didRenameVolumeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] _ in self?.refresh()
            })
        }
    }

    func refresh() {
        drives = mountedDrives()
        selected = drives.first { $0.path == selected?.path } ?? drives.first
    }

    func start() {
        guard !isRunning, let picked = selected, let target = drive(at: URL(fileURLWithPath: picked.path))
        else { return }
        let fileSize = sizeMiB << 20
        var run = Run(drive: picked, sizeMiB: sizeMiB, repeats: repeats)
        guard target.isWritable, target.freeBytes > Int64(fileSize) + 256 << 20 else {
            run.status = target.isWritable ? "Not enough free space" : "Drive is read-only"
            runs.insert(run, at: 0)
            return
        }
        runs.insert(run, at: 0)

        let token = Cancellation()
        cancellation = token
        progress = 0
        let id = run.id
        let repeats = self.repeats

        DispatchQueue.global(qos: .userInitiated).async {
            var status = "Finished"
            do {
                try withTestFile(in: picked.path) { fd in
                    for (index, spec) in allTests.enumerated() {
                        var samples: [Sample] = []
                        for pass in 0..<repeats {
                            DispatchQueue.main.async {
                                self.activity = "\(spec.name)  (\(pass + 1) of \(repeats))"
                                self.progress = Double(index * repeats + pass)
                                    / Double(allTests.count * repeats)
                            }
                            samples.append(try DiskBenchCore.run(
                                spec, fd: fd, fileSize: fileSize, seconds: 5, cancellation: token))
                        }
                        let result = median(samples)
                        DispatchQueue.main.async { self.update(id) { $0.samples[spec.name] = result } }
                    }
                }
            } catch is CancellationError {
                status = "Cancelled"
            } catch {
                status = "Failed: \(error)"
            }
            DispatchQueue.main.async {
                self.update(id) { $0.status = status }
                self.cancellation = nil
            }
        }
    }

    func cancel() {
        activity = "Cancelling…"
        cancellation?.cancel()
    }

    private func update(_ id: UUID, _ change: (inout Run) -> Void) {
        if let index = runs.firstIndex(where: { $0.id == id }) { change(&runs[index]) }
    }

    func copy(_ run: Run) {
        var lines = [
            "\(run.drive.name) (\(run.drive.summary), \(run.drive.model))",
            "Folder: \(run.drive.path)",
            "\(run.sizeMiB) MiB file, \(run.repeats) run(s), \(run.status.lowercased())",
            "Test\tMB/s\tIOPS",
        ]
        for spec in allTests {
            guard let s = run.samples[spec.name] else { continue }
            lines.append(String(format: "%@\t%.1f\t%.0f", spec.name, s.megabytesPerSecond, s.iops))
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }
}
