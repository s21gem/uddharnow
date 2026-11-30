import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/models.dart';

/// WebSocket to /ws/feed that reconnects with back-off. After a reconnect it
/// sends a `reconnected` event so screens reload what they missed.
class LiveFeed {
  final Uri uri;
  final _events = StreamController<LiveEvent>.broadcast();
  final connected = ValueNotifier<bool>(false);

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _retryTimer, _pingTimer;
  int _attempt = 0;
  bool _closed = false;
  bool _everConnected = false;
  bool _hadFailure = false;

  LiveFeed(this.uri) {
    _connect();
  }

  Stream<LiveEvent> get events => _events.stream;

  Future<void> _connect() async {
    if (_closed) return;
    try {
      final channel = WebSocketChannel.connect(uri);
      await channel.ready;
      if (_closed) {
        await channel.sink.close();
        return;
      }
      _channel = channel;
      _attempt = 0;
      connected.value = true;
      // also after a failed first try, since loads in between may have failed
      if (_everConnected || _hadFailure) _events.add(const LiveEvent('reconnected', {}));
      _everConnected = true;
      _hadFailure = false;
      _subscription = channel.stream.listen(_onMessage, onDone: _scheduleRetry, onError: (_) => _scheduleRetry());
      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) => _channel?.sink.add('ping'));
    } catch (_) {
      _scheduleRetry();
    }
  }

  void _onMessage(dynamic raw) {
    try {
      final json = jsonDecode(raw as String) as Map<String, dynamic>;
      final type = json['type'] as String? ?? '';
      if (type == 'pong' || type == 'hello') return;
      _events.add(LiveEvent(type, Map<String, dynamic>.from(json['data'] as Map? ?? const {})));
    } catch (_) {
      // skip bad messages
    }
  }

  void _scheduleRetry() {
    connected.value = false;
    _hadFailure = true;
    _pingTimer?.cancel();
    _subscription?.cancel();
    _channel = null;
    if (_closed) return;
    final seconds = [1, 2, 4, 8, 15, 30][_attempt.clamp(0, 5)];
    _attempt++;
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(seconds: seconds), _connect);
  }

  void dispose() {
    _closed = true;
    _retryTimer?.cancel();
    _pingTimer?.cancel();
    _subscription?.cancel();
    _channel?.sink.close();
    _events.close();
    connected.dispose();
  }
}
