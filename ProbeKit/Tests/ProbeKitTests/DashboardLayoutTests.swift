import ProbeKit
import Testing

@Test func foldAndResize() {
  let sizes: [Double] = [360, 810, 490, 720, 310]
  let results = sizes.map {
    DashboardLayout.twoColumns(availableWidth: $0, minimumColumn: 320, accessibility: false)
  }
  #expect(results == [false, true, false, true, false])
}

@Test func largerTextHasPriority() {
  #expect(
    !DashboardLayout.twoColumns(availableWidth: 800, minimumColumn: 410, accessibility: false))
  #expect(
    !DashboardLayout.twoColumns(availableWidth: 1000, minimumColumn: 320, accessibility: true))
}
