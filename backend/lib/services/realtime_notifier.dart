/// Pushes an event to every open connection of the given users.
abstract interface class RealtimeNotifier {
  void notifyUsers(
    Iterable<String> userIds,
    String event,
    Map<String, dynamic> data,
  );
}
