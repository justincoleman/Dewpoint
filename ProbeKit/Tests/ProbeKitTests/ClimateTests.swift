import Foundation
import ProbeKit
import Testing

@Test func capturedFrames() throws {
  for name in ["TP357 (2142)", "TP358 (2142)", "TP358S (2142)"] {
    let v = try #require(Sample.decode(name: name, bytes: [0xc2, 0xf1, 0, 29, 2, 44]))
    #expect(v.celsius == 24.1 && v.humidity == 29 && v.battery == "Good")
  }
  let s = try #require(Sample.decode(name: "TP357S (2142)", bytes: [0xc2, 0xee, 0, 41, 34, 11, 1]))
  #expect(s.celsius == 23.8 && s.humidity == 41 && s.battery == "Good")
  #expect(Sample.decode(name: "TP393 (9376)", bytes: [194, 242, 0, 53, 2, 44])?.humidity == 53)
}

@Test func synthetic350() throws {
  let s = try #require(Sample.decode(name: "TP350(A)", bytes: [194, 206, 255, 100, 0, 0]))
  #expect(s.celsius == -5 && s.temperature(true) == "23.0°F")
  #expect(abs(try #require(s.dewPoint) + 5) < 0.001)
  #expect(s.battery == "Low")
}

@Test func rejectsInvalid() {
  for frame: [UInt8] in [
    [], [194, 1, 0, 20, 2], [194, 255, 255, 255, 2, 0], [194, 1, 0, 101, 2, 0],
    [194, 0, 64, 55, 2, 0], [0, 1, 0, 30, 2, 0],
  ] {
    #expect(Sample.decode(name: "TP350", bytes: frame) == nil)
  }
  #expect(Sample.decode(name: "TP960", bytes: [194, 200, 0, 50, 2, 44]) == nil)
}

@Test func history() throws {
  func sample(_ seconds: Double) -> Sample {
    Sample.decode(
      name: "TP359", bytes: [194, 200, 0, 50, 2, 44], at: Date(timeIntervalSince1970: seconds))!
  }
  var r = Room(id: UUID(), name: "TP359", sample: sample(0))
  r.receive(sample(10))
  #expect(r.history.count == 1 && r.latest == sample(10))
  r.receive(sample(60))
  r.receive(sample(86401))
  #expect(r.history == [sample(60), sample(86401)])
  let data = try JSONEncoder().encode(r)
  #expect(try JSONDecoder().decode(Room.self, from: data).history == r.history)
}
