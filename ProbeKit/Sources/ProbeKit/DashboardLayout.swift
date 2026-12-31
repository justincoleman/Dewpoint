public enum DashboardLayout {
  /// Use the current proposed size, including when a scene is resized in Split View.
  /// Tall windows stack full-width cards instead, so charts keep their width.
  public static func twoColumns(
    availableWidth: Double, availableHeight: Double, minimumColumn: Double, accessibility: Bool
  ) -> Bool {
    !accessibility && availableWidth > availableHeight && availableWidth >= 2 * minimumColumn + 1
  }
}
