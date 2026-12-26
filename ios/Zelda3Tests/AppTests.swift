import Testing

/// The tests that use what the app has one of: its window, its controllers, its stand-in for
/// iCloud. They run one after the other.
@MainActor @Suite(.serialized) enum AppTests {}
