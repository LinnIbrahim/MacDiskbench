import Foundation

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

func errnoFailure(_ what: String) -> Failure {
    Failure("\(what): \(String(cString: strerror(errno)))")
}

enum Pattern { case sequential, random }
enum Operation { case read, write }

struct TestSpec {
    let name: String
    let pattern: Pattern
    let operation: Operation
    let blockSize: Int
    let queueDepth: Int
}

let allTests: [TestSpec] = [
    // Sequential write goes first: it also fills the test file with real data.
    TestSpec(name: "SEQ 1M  QD1  write", pattern: .sequential, operation: .write, blockSize: 1 << 20, queueDepth: 1),
    TestSpec(name: "SEQ 1M  QD1  read", pattern: .sequential, operation: .read, blockSize: 1 << 20, queueDepth: 1),
    TestSpec(name: "SEQ 1M  QD8  write", pattern: .sequential, operation: .write, blockSize: 1 << 20, queueDepth: 8),
    TestSpec(name: "SEQ 1M  QD8  read", pattern: .sequential, operation: .read, blockSize: 1 << 20, queueDepth: 8),
    TestSpec(name: "RND 4K  QD1  read", pattern: .random, operation: .read, blockSize: 4096, queueDepth: 1),
    TestSpec(name: "RND 4K  QD1  write", pattern: .random, operation: .write, blockSize: 4096, queueDepth: 1),
    TestSpec(name: "RND 4K  QD32 read", pattern: .random, operation: .read, blockSize: 4096, queueDepth: 32),
    TestSpec(name: "RND 4K  QD32 write", pattern: .random, operation: .write, blockSize: 4096, queueDepth: 32),
]

struct Sample: Codable {
    let megabytesPerSecond: Double
    let iops: Double
    let averageLatencyMicros: Double
    let p99LatencyMicros: Double
}

/// Flushes to the physical medium. Falls back to fsync where F_FULLFSYNC is unsupported.
func flush(_ fd: Int32) throws {
    if fcntl(fd, F_FULLFSYNC) == -1 && fsync(fd) == -1 {
        throw errnoFailure("flush failed")
    }
}

/// Page-aligned buffer of random bytes, so compressing controllers get no shortcut.
func makeBuffer(_ size: Int) -> UnsafeMutableRawPointer {
    let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: Int(getpagesize()))
    arc4random_buf(buffer, size)
    return buffer
}

/// Runs one test. Each unit of queue depth is a thread doing synchronous I/O.
/// Sequential tests make one pass over the file; random tests run for `seconds`.
func run(_ spec: TestSpec, fd: Int32, fileSize: Int, seconds: Double) throws -> Sample {
    let blocks = fileSize / spec.blockSize
    let lock = NSLock()
    var nextBlock = 0
    var latencies: [UInt64] = []
    var failure: Failure?
    let group = DispatchGroup()

    let start = DispatchTime.now().uptimeNanoseconds
    let deadline = start + UInt64(seconds * 1e9)

    for _ in 0..<spec.queueDepth {
        group.enter()
        let thread = Thread {
            let buffer = makeBuffer(spec.blockSize)
            var mine: [UInt64] = []
            var error: Failure?
            var random = SystemRandomNumberGenerator()

            while true {
                let block: Int
                if spec.pattern == .sequential {
                    lock.lock()
                    block = nextBlock
                    nextBlock += 1
                    lock.unlock()
                    if block >= blocks { break }
                } else {
                    if DispatchTime.now().uptimeNanoseconds >= deadline { break }
                    block = Int.random(in: 0..<blocks, using: &random)
                }

                let offset = off_t(block) * off_t(spec.blockSize)
                let before = DispatchTime.now().uptimeNanoseconds
                let done = spec.operation == .read
                    ? pread(fd, buffer, spec.blockSize, offset)
                    : pwrite(fd, buffer, spec.blockSize, offset)
                if done != spec.blockSize {
                    error = done < 0 ? errnoFailure(spec.name) : Failure("\(spec.name): short transfer")
                    break
                }
                mine.append(DispatchTime.now().uptimeNanoseconds - before)
            }

            buffer.deallocate()
            lock.lock()
            latencies += mine
            if let error { failure = error }
            lock.unlock()
            group.leave()
        }
        thread.start()
    }

    group.wait()
    if let failure { throw failure }
    // Writes are not finished until they are on the medium, so the flush is timed.
    if spec.operation == .write { try flush(fd) }
    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9

    guard !latencies.isEmpty else { throw Failure("\(spec.name): no I/O completed") }
    latencies.sort()
    let count = Double(latencies.count)
    return Sample(
        megabytesPerSecond: count * Double(spec.blockSize) / elapsed / 1e6,
        iops: count / elapsed,
        averageLatencyMicros: Double(latencies.reduce(0, +)) / count / 1e3,
        p99LatencyMicros: Double(latencies[min(latencies.count - 1, Int(count * 0.99))]) / 1e3
    )
}

/// The sample with the median throughput.
func median(_ samples: [Sample]) -> Sample {
    samples.sorted { $0.megabytesPerSecond < $1.megabytesPerSecond }[samples.count / 2]
}

// Path of the live test file, kept as a C string so the signal handler can remove it.
private var cleanupPath: UnsafeMutablePointer<CChar>?

/// Creates a temporary file in `directory`, hands it to `body`, and always removes it.
func withTestFile<T>(in directory: String, _ body: (Int32) throws -> T) throws -> T {
    let path = (directory as NSString).appendingPathComponent(".diskbench-\(UUID().uuidString).tmp")
    let fd = open(path, O_RDWR | O_CREAT | O_EXCL, 0o600)
    guard fd >= 0 else { throw errnoFailure("cannot create test file in \(directory)") }
    cleanupPath = strdup(path)
    for sig in [SIGINT, SIGTERM, SIGHUP] {
        signal(sig) { _ in
            if let path = cleanupPath { unlink(path) }
            _exit(130)
        }
    }
    defer {
        close(fd)
        unlink(path)
    }
    // Bypass the page cache, otherwise we would be measuring RAM.
    guard fcntl(fd, F_NOCACHE, 1) != -1 else { throw errnoFailure("cannot disable caching") }
    return try body(fd)
}
