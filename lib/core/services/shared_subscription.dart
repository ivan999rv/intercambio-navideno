import 'dart:async';

/// Shares a live query while listeners are present and replays its latest result.
Stream<T> shareLatest<T extends Object>(Stream<T> Function() source) {
  final listeners = <MultiStreamController<T>>{};
  StreamSubscription<T>? upstream;
  T? latest;
  var generation = 0;
  return Stream.multi((listener) {
    listeners.add(listener);
    if (latest case final value?) listener.add(value);
    if (upstream == null) {
      final current = ++generation;
      upstream = source().listen(
        (value) {
          if (current != generation) return;
          latest = value;
          for (final target in listeners) {
            target.add(value);
          }
        },
        onError: (Object error, StackTrace stack) {
          if (current != generation) return;
          generation++;
          final failed = upstream;
          upstream = null;
          unawaited(failed?.cancel());
          latest = null;
          for (final target in listeners) {
            target.addError(error, stack);
          }
        },
        onDone: () {
          if (current != generation) return;
          for (final target in listeners.toList()) {
            unawaited(target.close());
          }
        },
      );
    }
    listener.onCancel = () async {
      listeners.remove(listener);
      if (listeners.isNotEmpty) return;
      generation++;
      latest = null;
      final previous = upstream;
      upstream = null;
      await previous?.cancel();
    };
  }, isBroadcast: true);
}
