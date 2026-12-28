import Testing
@testable import ProbeKit

/// Frames captured from real devices, copied with their expected values from the tests in
/// thermopro-ble (MIT). There, the company ID and the payload are kept apart. Here they are
/// joined again, as Core Bluetooth delivers them.
struct ProbeBroadcastTests {
    private func record(_ companyID: UInt16, _ payload: [UInt8]) -> [UInt8] {
        [UInt8(companyID & 0xFF), UInt8(companyID >> 8)] + payload
    }

    @Test func decodesTP960() throws {
        let broadcast = try #require(ProbeBroadcast(manufacturerRecord: record(14848, [0x00, 0x30, 0x08, 0x38, 0x00])))
        #expect(broadcast.probeNumber == 1)
        #expect(broadcast.meatCelsius == 28)
        #expect(broadcast.ambientCelsius == 26)
        #expect(broadcast.batteryPercent.rounded() == 9)
        #expect(broadcast.isPlausible)
    }

    @Test func decodesSecondProbeOfTP962() throws {
        let broadcast = try #require(ProbeBroadcast(manufacturerRecord: record(14081, [0x00, 0x3B, 0x0B, 0x37, 0x00])))
        #expect(broadcast.probeNumber == 2)
        #expect(broadcast.meatCelsius == 25)
        #expect(broadcast.ambientCelsius == 25)
        #expect(broadcast.batteryPercent == 100)
    }

    @Test func decodesFirstProbeOfTP962() throws {
        let broadcast = try #require(ProbeBroadcast(manufacturerRecord: record(17152, [0x00, 0x17, 0x0A, 0x43, 0x00])))
        #expect(broadcast.probeNumber == 1)
        #expect(broadcast.meatCelsius == 37)
        #expect(broadcast.ambientCelsius == 37)
        #expect(broadcast.batteryPercent.rounded() == 82)
    }

    @Test func ignoresTheAddressInThirteenByteFrames() throws {
        let payload: [UInt8] = [0x00, 0x48, 0x0A, 0x33, 0x00, 0xFF, 0xEE, 0xDD, 0xCC, 0xBB, 0xAA]
        let broadcast = try #require(ProbeBroadcast(manufacturerRecord: record(13056, payload)))
        #expect(broadcast.meatCelsius == 21)
        #expect(broadcast.ambientCelsius == 21)
    }

    @Test func decodesTP972() throws {
        let payload: [UInt8] = [
            0x00, 0xA6, 0x0A, 0xCD, 0xEC, 0xFF, 0x42, 0x9A, 0x69, 0x00, 0x43,
            0x9A, 0x69, 0x00, 0x43, 0x6C, 0x54, 0x73, 0x77, 0x44, 0xF8,
        ]
        let broadcast = try #require(ProbeBroadcast(manufacturerRecord: record(36096, payload)))
        #expect(broadcast.probeNumber == 1)
        #expect(abs(broadcast.meatCelsius - 23.3) < 0.05)
        #expect(broadcast.ambientCelsius.rounded(.towardZero) == 30)
        #expect(broadcast.batteryPercent.rounded() == 95)
    }

    /// Captured from a connected twin unit.
    @Test func decodesReadingsSentOverAConnection() throws {
        let first = try #require(ProbeBroadcast.manufacturerRecord(fromNotification: [0x10, 0x00, 0x33, 0x00, 0x3D, 0x0A, 0x33, 0x00]))
        let second = try #require(ProbeBroadcast.manufacturerRecord(fromNotification: [0x10, 0x01, 0x1D, 0x00, 0x0F, 0x09, 0x1D, 0x00]))
        let probes = [first, second].compactMap(ProbeBroadcast.init(manufacturerRecord:))
        #expect(probes.map(\.probeNumber) == [1, 2])
        #expect(probes.map(\.meatCelsius) == [21, -1])
        #expect(probes.map(\.ambientCelsius) == [21, -1])
        #expect(ProbeBroadcast.manufacturerRecord(fromNotification: [0x11, 0, 0, 0, 0, 0, 0, 0]) == nil)
        #expect(ProbeBroadcast.manufacturerRecord(fromNotification: []) == nil)
    }

    @Test func rejectsUnknownLengths() {
        for length in 0...40 where ![7, 13, 23].contains(length) {
            #expect(ProbeBroadcast(manufacturerRecord: Array(repeating: 0x3A, count: length)) == nil)
        }
    }

    @Test func flagsImplausibleFrames() {
        let empty = ProbeBroadcast(manufacturerRecord: Array(repeating: 0x00, count: 7))
        let full = ProbeBroadcast(manufacturerRecord: Array(repeating: 0xFF, count: 7))
        #expect(empty?.isPlausible == false)
        #expect(full?.isPlausible == false)
    }

    @Test func coversTheRangeInTheManual() throws {
        for (meat, ambient) in [(-10, -10), (100, 300)] {
            let frame = SimulatedCook.frame(meatCelsius: meat, batteryRaw: 2500, ambientCelsius: ambient)
            let broadcast = try #require(ProbeBroadcast(manufacturerRecord: frame))
            #expect(broadcast.meatCelsius == Double(meat))
            #expect(broadcast.ambientCelsius == Double(ambient))
            #expect(broadcast.isPlausible)
        }
    }

    @Test func recognizesProbesByNameOrService() {
        #expect(ProbeBroadcast.isLikelyProbe(name: "TP960R (0000)", serviceUUIDs: []))
        #expect(ProbeBroadcast.isLikelyProbe(name: "TP972S", serviceUUIDs: []))
        #expect(ProbeBroadcast.isLikelyProbe(name: nil, serviceUUIDs: ["72fbb631-6f6b-d1ba-db55-2ee6fdd942bd"]))
        #expect(!ProbeBroadcast.isLikelyProbe(name: "TP357 (ABCD)", serviceUUIDs: []))
        #expect(!ProbeBroadcast.isLikelyProbe(name: nil, serviceUUIDs: ["180F"]))
    }

    @Test func formatsHex() {
        #expect([UInt8]([0x00, 0x3A, 0xFF]).hexString == "00 3A FF")
    }
}
