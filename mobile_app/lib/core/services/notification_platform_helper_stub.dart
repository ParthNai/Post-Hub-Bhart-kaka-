class NotificationPlatformHelper {
  Future<void> initialize({
    required void Function(String payload) onSelectPayload,
  }) async {}

  Future<void> requestPermission() async {}

  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String imageUrl = '',
    String? payload,
  }) async {}
}
