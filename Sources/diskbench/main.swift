import DiskBenchCore
import Foundation

let usage = """
usage:
  diskbench list                    show mounted drives
  diskbench run <path> [options]    benchmark the drive that holds <path>
  diskbench all [options]           benchmark every writable drive, one at a time

options:
  --size <MiB>     test file size (default 1024)
  --seconds <n>    duration of each random test (default 5)
  --runs <n>       repeat each test, report the median (default 3)
  --json <file>    also write the results as JSON
"""

struct Options {
    var sizeMiB = 1024
    var seconds = 5.0
    var runs = 3
    var json: String?
}

struct Result: Codable {
    let test: String
    let sample: Sample
}

struct Report: Codable {
    let drive: Drive
    let sizeMiB: Int
    let secondsPerRandomTest: Double
    let runs: Int
    let results: [Result]
}

func parse(_ arguments: [String]) throws -> Options {
    var options = Options()
    var rest = arguments[...]
    while let flag = rest.popFirst() {
        guard let value = rest.popFirst() else { throw Failure("\(flag) needs a value") }
        switch flag {
        case "--size":
            guard let n = Int(value), (16...1_048_576).contains(n) else {
                throw Failure("--size must be 16 to 1048576 MiB")
            }
            options.sizeMiB = n
        case "--seconds":
            guard let n = Double(value), n > 0, n <= 3600 else {
                throw Failure("--seconds must be above 0 and at most 3600")
            }
            options.seconds = n
        case "--runs":
            guard let n = Int(value), (1...100).contains(n) else {
                throw Failure("--runs must be 1 to 100")
            }
            options.runs = n
        case "--json":
            options.json = value
        default:
            throw Failure("unknown option \(flag)")
        }
    }
    return options
}

func gigabytes(_ bytes: Int64) -> String { String(format: "%.0f GB", Double(bytes) / 1e9) }

func pad(_ text: String, _ width: Int) -> String {
    text.count >= width ? text : text + String(repeating: " ", count: width - text.count)
}

func describe(_ drive: Drive) -> String {
    "\(drive.isExternal ? "external" : "internal"), \(drive.connection), \(drive.fileSystem), \(drive.model)"
}

func benchmark(_ target: Drive, _ options: Options) throws -> Report {
    guard target.isWritable else { throw Failure("\(target.name) is read-only") }
    let fileSize = options.sizeMiB << 20
    // Leave some headroom so the drive never fills up completely.
    guard target.freeBytes > Int64(fileSize) + 256 << 20 else {
        throw Failure("not enough free space on \(target.name); try a smaller --size")
    }

    print("\n\(target.name)  (\(describe(target)))")
    print("\(options.sizeMiB) MiB file, \(options.runs) run(s), median shown\n")
    print("test                      MB/s        IOPS    avg µs    p99 µs")

    let results = try withTestFile(in: target.path) { fd in
        try allTests.map { spec in
            let samples = try (0..<options.runs).map { _ in
                try run(spec, fd: fd, fileSize: fileSize, seconds: options.seconds)
            }
            let s = median(samples)
            print(pad(spec.name, 22)
                + String(format: "%8.1f  %10.0f  %8.0f  %8.0f",
                         s.megabytesPerSecond, s.iops, s.averageLatencyMicros, s.p99LatencyMicros))
            return Result(test: spec.name, sample: s)
        }
    }
    return Report(drive: target, sizeMiB: options.sizeMiB,
                  secondsPerRandomTest: options.seconds, runs: options.runs, results: results)
}

func save(_ reports: [Report], to file: String?) throws {
    guard let file else { return }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(reports).write(to: URL(fileURLWithPath: file))
    print("\nsaved \(file)")
}

func main() throws {
    setvbuf(stdout, nil, _IOLBF, 0)  // show each row as it finishes, even when piped
    var arguments = Array(CommandLine.arguments.dropFirst())
    let command = arguments.isEmpty ? "help" : arguments.removeFirst()

    switch command {
    case "list":
        for d in mountedDrives() {
            print("\(d.name)\(d.isWritable ? "" : "  [read-only]")")
            print("  path: \(d.path)")
            print("  \(describe(d))")
            print("  \(gigabytes(d.freeBytes)) free of \(gigabytes(d.totalBytes))")
        }
    case "run":
        guard !arguments.isEmpty else { throw Failure(usage) }
        let path = arguments.removeFirst()
        let options = try parse(arguments)
        let url = URL(fileURLWithPath: path)
        guard let target = drive(at: url) else { throw Failure("no such path, or not a local drive: \(path)") }
        try save([benchmark(target, options)], to: options.json)
    case "all":
        let options = try parse(arguments)
        var reports: [Report] = []
        var failed = false
        for target in mountedDrives() where target.isWritable {
            do {
                reports.append(try benchmark(target, options))
            } catch {
                fputs("skipped \(target.name): \(error)\n", stderr)
                failed = true
            }
        }
        try save(reports, to: options.json)
        if failed { exit(1) }
    case "help", "-h", "--help":
        print(usage)
    default:
        throw Failure(usage)
    }
}

do {
    try main()
} catch {
    fputs("\(error)\n", stderr)
    exit(1)
}
