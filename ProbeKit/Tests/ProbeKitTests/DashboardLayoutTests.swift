import ProbeKit
import Testing

@Test func foldAndResize() {
  // Closed, open wide, Split View, open tall, narrow landscape.
  let sizes: [(Double, Double)] = [(382, 600), (867, 580), (430, 580), (669, 860), (600, 300)]
  let results = sizes.map {
    DashboardLayout.twoColumns(
      availableWidth: $0.0, availableHeight: $0.1, minimumColumn: 320, accessibility: false)
  }
  #expect(results == [false, true, false, false, false])
}

@Test func largerTextHasPriority() {
  #expect(
    !DashboardLayout.twoColumns(
      availableWidth: 800, availableHeight: 500, minimumColumn: 410, accessibility: false))
  #expect(
    !DashboardLayout.twoColumns(
      availableWidth: 1000, availableHeight: 500, minimumColumn: 320, accessibility: true))
}
