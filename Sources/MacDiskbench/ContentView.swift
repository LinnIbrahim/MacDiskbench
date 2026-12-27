import DiskBenchCore
import SwiftUI

struct ContentView: View {
    @StateObject var model = Model()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            controls
            if let drive = model.selected {
                Text("\(drive.summary) · \(drive.model)\nTests in \(drive.path)")
                    .font(.callout)
                    .foregroundColor(.secondary)
            }
            if model.isRunning {
                ProgressView(value: model.progress) { Text(model.activity).font(.callout) }
            }
            Divider()
            if model.runs.isEmpty {
                Text("Pick a drive and press Run.")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        ForEach(model.runs) { run in
                            ResultCard(run: run) { model.copy(run) }
                        }
                    }
                }
            }
        }
        .padding()
        .frame(minWidth: 560, minHeight: 560)
    }

    private var controls: some View {
        HStack {
            Picker("Drive", selection: $model.selected) {
                ForEach(model.drives, id: \.self) { drive in
                    // Names can repeat ("Untitled"), so the folder tells them apart.
                    Text("\(drive.name)  (\(drive.path))\(drive.isWritable ? "" : " – read-only")")
                        .tag(Optional(drive))
                }
            }
            .disabled(model.isRunning)
            Picker("Size", selection: $model.sizeMiB) {
                Text("256 MiB").tag(256)
                Text("1 GiB").tag(1024)
                Text("4 GiB").tag(4096)
            }
            .fixedSize()
            .disabled(model.isRunning)
            Picker("Runs", selection: $model.repeats) {
                Text("1").tag(1)
                Text("3").tag(3)
            }
            .fixedSize()
            .disabled(model.isRunning)
            if model.isRunning {
                Button("Cancel") { model.cancel() }
            } else {
                Button("Run") { model.start() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.selected?.isWritable != true)
            }
        }
    }
}

struct ResultCard: View {
    let run: Run
    let copy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(run.drive.name).font(.title.bold())
                Spacer()
                Button("Copy", action: copy)
            }
            Text("\(run.drive.summary) · \(run.drive.model)\n\(run.drive.path)")
                .font(.caption)
                .foregroundColor(.secondary)
            row("Test", "MB/s", "IOPS", "p99 µs").font(.caption.bold())
            ForEach(allTests, id: \.name) { spec in
                let s = run.samples[spec.name]
                row(spec.name,
                    s.map { String(format: "%.1f", $0.megabytesPerSecond) } ?? "–",
                    s.map { String(format: "%.0f", $0.iops) } ?? "–",
                    s.map { String(format: "%.0f", $0.p99LatencyMicros) } ?? "–")
            }
            Text("\(run.status) · \(run.sizeMiB) MiB · \(run.repeats) run(s) · "
                 + run.started.formatted(date: .abbreviated, time: .shortened))
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.1)))
    }

    private func row(_ name: String, _ speed: String, _ iops: String, _ latency: String) -> some View {
        HStack {
            Text(name).frame(maxWidth: .infinity, alignment: .leading)
            Text(speed).frame(width: 90, alignment: .trailing)
            Text(iops).frame(width: 90, alignment: .trailing)
            Text(latency).frame(width: 80, alignment: .trailing)
        }
        .font(.system(.body, design: .monospaced))
    }
}
