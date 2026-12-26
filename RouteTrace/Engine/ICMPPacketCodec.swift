import Foundation

/// Pure-Swift RFC 792 (ICMPv4) & RFC 4443 (ICMPv6) packet codec.
/// Designed specifically to handle Darwin SOCK_DGRAM + IPPROTO_ICMP/IPPROTO_ICMPV6 receive semantics.
enum ICMPPacketCodec {

    enum ParsedReply: Equatable, Sendable {
        case echoReply(identifier: UInt16, sequence: UInt16)
        case timeExceeded(originalIdentifier: UInt16, originalSequence: UInt16)
        case destinationUnreachable(code: UInt8, originalIdentifier: UInt16, originalSequence: UInt16)
        case unrelated
    }

    // MARK: - Encoding

    /// Builds an ICMPv4 Echo Request (type 8, code 0) with valid RFC 1071 checksum.
    static func buildIPv4EchoRequest(identifier: UInt16, sequence: UInt16, payloadSize: Int = 32) -> Data {
        let totalLength = 8 + max(0, payloadSize)
        var bytes = [UInt8](repeating: 0, count: totalLength)

        bytes[0] = 8 // Echo Request
        bytes[1] = 0 // Code 0
        // bytes[2..3] = checksum (filled below)
        bytes[4] = UInt8((identifier >> 8) & 0xFF)
        bytes[5] = UInt8(identifier & 0xFF)
        bytes[6] = UInt8((sequence >> 8) & 0xFF)
        bytes[7] = UInt8(sequence & 0xFF)

        // Deterministic payload signature ("RT" + pattern) for diagnostics
        if payloadSize > 0 {
            let signature: [UInt8] = [0x52, 0x54, 0x31, 0x30] // "RT10"
            for i in 0..<payloadSize {
                bytes[8 + i] = signature[i % signature.count] ^ UInt8(i & 0xFF)
            }
        }

        let checksum = internetChecksum(bytes)
        bytes[2] = UInt8((checksum >> 8) & 0xFF)
        bytes[3] = UInt8(checksum & 0xFF)

        return Data(bytes)
    }

    /// Builds an ICMPv6 Echo Request (type 128, code 0). Kernel computes ICMPv6 pseudo-header checksum.
    static func buildIPv6EchoRequest(identifier: UInt16, sequence: UInt16, payloadSize: Int = 32) -> Data {
        let totalLength = 8 + max(0, payloadSize)
        var bytes = [UInt8](repeating: 0, count: totalLength)

        bytes[0] = 128 // ICMPv6 Echo Request
        bytes[1] = 0
        bytes[2] = 0
        bytes[3] = 0
        bytes[4] = UInt8((identifier >> 8) & 0xFF)
        bytes[5] = UInt8(identifier & 0xFF)
        bytes[6] = UInt8((sequence >> 8) & 0xFF)
        bytes[7] = UInt8(sequence & 0xFF)

        if payloadSize > 0 {
            let signature: [UInt8] = [0x52, 0x54, 0x36, 0x30] // "RT60"
            for i in 0..<payloadSize {
                bytes[8 + i] = signature[i % signature.count] ^ UInt8(i & 0xFF)
            }
        }

        return Data(bytes)
    }

    /// RFC 1071 16-bit one's complement checksum.
    static func internetChecksum(_ bytes: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var idx = 0
        let count = bytes.count

        while idx + 1 < count {
            let word = (UInt32(bytes[idx]) << 8) | UInt32(bytes[idx + 1])
            sum += word
            idx += 2
        }

        if idx < count {
            sum += UInt32(bytes[idx]) << 8
        }

        while (sum >> 16) != 0 {
            sum = (sum & 0xFFFF) + (sum >> 16)
        }

        return ~UInt16(sum & 0xFFFF)
    }

    // MARK: - Decoding (IPv4)

    /// Parses a packet received from Darwin AF_INET / SOCK_DGRAM / IPPROTO_ICMP.
    /// Darwin normally prepends the outer IPv4 header, though this parser also safely supports headerless ICMP frames.
    static func parseIPv4Response(_ data: Data) -> ParsedReply {
        let bytes = [UInt8](data)
        guard bytes.count >= 8 else { return .unrelated }

        let icmpOffset: Int
        let version = bytes[0] >> 4
        let ihl = Int(bytes[0] & 0x0F) * 4
        if version == 4 && ihl >= 20 && bytes.count >= ihl + 8 {
            icmpOffset = ihl
        } else {
            icmpOffset = 0
        }

        guard bytes.count >= icmpOffset + 8 else { return .unrelated }
        let icmpType = bytes[icmpOffset]
        let icmpCode = bytes[icmpOffset + 1]

        switch icmpType {
        case 0: // Echo Reply
            let id = readUInt16BigEndian(bytes, at: icmpOffset + 4)
            let seq = readUInt16BigEndian(bytes, at: icmpOffset + 6)
            return .echoReply(identifier: id, sequence: seq)

        case 11, 3: // Time Exceeded (11) or Destination Unreachable (3)
            let innerIPOffset = icmpOffset + 8
            guard bytes.count >= innerIPOffset + 20 else { return .unrelated }
            let innerVersion = bytes[innerIPOffset] >> 4
            let innerIHL = Int(bytes[innerIPOffset] & 0x0F) * 4
            guard innerVersion == 4, innerIHL >= 20 else { return .unrelated }

            let innerICMPOffset = innerIPOffset + innerIHL
            guard bytes.count >= innerICMPOffset + 8 else { return .unrelated }
            // Verify the quoted inner packet was our ICMP Echo Request (type 8)
            guard bytes[innerICMPOffset] == 8 else { return .unrelated }

            let origID = readUInt16BigEndian(bytes, at: innerICMPOffset + 4)
            let origSeq = readUInt16BigEndian(bytes, at: innerICMPOffset + 6)

            if icmpType == 11 {
                return .timeExceeded(originalIdentifier: origID, originalSequence: origSeq)
            } else {
                return .destinationUnreachable(code: icmpCode, originalIdentifier: origID, originalSequence: origSeq)
            }

        default:
            return .unrelated
        }
    }

    // MARK: - Decoding (IPv6)

    /// Parses a packet received from Darwin AF_INET6 / SOCK_DGRAM / IPPROTO_ICMPV6 (no outer IPv6 header).
    static func parseIPv6Response(_ data: Data) -> ParsedReply {
        let bytes = [UInt8](data)
        guard bytes.count >= 8 else { return .unrelated }

        let icmpType = bytes[0]
        let icmpCode = bytes[1]

        switch icmpType {
        case 129: // ICMPv6 Echo Reply
            let id = readUInt16BigEndian(bytes, at: 4)
            let seq = readUInt16BigEndian(bytes, at: 6)
            return .echoReply(identifier: id, sequence: seq)

        case 3, 1: // Time Exceeded (3) or Destination Unreachable (1)
            // After 8-byte ICMPv6 header comes the 40-byte original IPv6 header + original ICMPv6 header
            let innerIPv6Offset = 8
            let innerICMPOffset = innerIPv6Offset + 40
            guard bytes.count >= innerICMPOffset + 8 else { return .unrelated }
            guard (bytes[innerIPv6Offset] >> 4) == 6 else { return .unrelated }
            // Verify original ICMPv6 Echo Request (type 128)
            guard bytes[innerICMPOffset] == 128 else { return .unrelated }

            let origID = readUInt16BigEndian(bytes, at: innerICMPOffset + 4)
            let origSeq = readUInt16BigEndian(bytes, at: innerICMPOffset + 6)

            if icmpType == 3 {
                return .timeExceeded(originalIdentifier: origID, originalSequence: origSeq)
            } else {
                return .destinationUnreachable(code: icmpCode, originalIdentifier: origID, originalSequence: origSeq)
            }

        default:
            return .unrelated
        }
    }

    // MARK: - Utilities

    private static func readUInt16BigEndian(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
    }
}
