import Synchronization

/// Lock-free, allocation-free Double stored as the bit pattern of a UInt64.
/// Safe to read from the real-time audio render thread.
final class AtomicDouble: Sendable {
    private let bits: Atomic<UInt64>
    init(_ value: Double) { bits = Atomic(value.bitPattern) }
    func load() -> Double { Double(bitPattern: bits.load(ordering: .relaxed)) }
    func store(_ value: Double) { bits.store(value.bitPattern, ordering: .relaxed) }
}
