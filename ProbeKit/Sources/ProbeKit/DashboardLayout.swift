public enum DashboardLayout {
  /// Use the current proposed width, including when a scene is resized in Split View.
  public static func twoColumns(availableWidth: Double, minimumColumn: Double, accessibility: Bool)
    -> Bool
  {
    !accessibility && availableWidth >= 2 * minimumColumn + 1
  }
}
