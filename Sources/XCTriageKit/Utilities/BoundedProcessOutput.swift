import Foundation

// Callers serialize access to this buffer while draining a child's output.
final class BoundedProcessOutput: @unchecked Sendable {
    private let maximumBytes: Int
    private(set) var data = Data()
    private(set) var truncated = false

    init(maximumBytes: Int) {
        precondition(maximumBytes > 0)
        self.maximumBytes = maximumBytes
    }

    func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        if chunk.count >= maximumBytes {
            data = Data(chunk.suffix(maximumBytes))
            truncated = true
            return
        }

        data.append(chunk)
        if data.count > maximumBytes {
            data.removeFirst(data.count - maximumBytes)
            truncated = true
        }
    }

    func text(stream: String) -> String {
        let output = String(bytes: data, encoding: .utf8) ?? ""
        guard truncated else { return output }
        return "[\(stream) output truncated; showing the last \(maximumBytes) bytes]\n" + output
    }
}
