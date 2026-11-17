import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import 'api_client.dart';
import 'live_feed.dart';

/// Set in main() with the loaded SharedPreferences.
final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('override in main'));

// ---------------------------------------------------------------------------
// Server address (editable in Settings, needed for phones on the hotspot)
// ---------------------------------------------------------------------------
String defaultServerUrl() {
  if (kIsWeb) {
    final base = Uri.base;
    // Behind Caddy on the VPS the API shares the web app's address;
    // in development the API listens on port 8000 of the same host.
    final defaultPort = base.port == 80 || base.port == 443;
    return defaultPort ? base.origin : '${base.scheme}://${base.host}:8000';
  }
  return 'http://10.0.2.2:8000'; // Android emulator -> this computer
}

class ServerUrlNotifier extends Notifier<String> {
  static const key = 'server_url';

  @override
  String build() => ref.read(prefsProvider).getString(key) ?? defaultServerUrl();

  Future<void> set(String url) async {
    var clean = url.trim();
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    if (!clean.startsWith('http://') && !clean.startsWith('https://')) clean = 'http://$clean';
    await ref.read(prefsProvider).setString(key, clean);
    state = clean;
  }
}

final serverUrlProvider = NotifierProvider<ServerUrlNotifier, String>(ServerUrlNotifier.new);

/// Random ID for guest reports (the server limits guests per device).
final deviceIdProvider = Provider<String>((ref) {
  final prefs = ref.read(prefsProvider);
  var id = prefs.getString('device_id');
  if (id == null) {
    final random = Random.secure();
    id = 'dev-${List.generate(12, (_) => random.nextInt(16).toRadixString(16)).join()}';
    prefs.setString('device_id', id);
  }
  return id;
});

// ---------------------------------------------------------------------------
// Session
// ---------------------------------------------------------------------------
class Session {
  final String token;
  final User user;
  const Session(this.token, this.user);
}

/// Secure storage on phones; falls back to SharedPreferences where it is
/// unavailable (for example plain-http web pages).
class _TokenStore {
  final SharedPreferences prefs;
  static const _secure = FlutterSecureStorage();
  _TokenStore(this.prefs);

  Future<void> write(String key, String value) async {
    try {
      await _secure.write(key: key, value: value);
    } catch (_) {
      await prefs.setString(key, value);
    }
  }

  Future<String?> read(String key) async {
    try {
      return await _secure.read(key: key) ?? prefs.getString(key);
    } catch (_) {
      return prefs.getString(key);
    }
  }

  Future<void> clear(String key) async {
    try {
      await _secure.delete(key: key);
    } catch (_) {}
    await prefs.remove(key);
  }
}

class SessionNotifier extends Notifier<Session?> {
  static const _key = 'session';
  late final _TokenStore _store = _TokenStore(ref.read(prefsProvider));

  @override
  Session? build() => null;

  /// Restore a saved session, then check it is still valid on the server.
  Future<void> restore() async {
    final raw = await _store.read(_key);
    if (raw == null) return;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      state = Session(json['token'], User.fromJson(json['user']));
    } catch (_) {
      await _store.clear(_key);
      return;
    }
    try {
      final user = await ApiClient(ref.read(serverUrlProvider), state!.token).me();
      state = Session(state!.token, user);
    } on ApiException catch (e) {
      if (e.status == 401) await signOut(callServer: false);
    }
  }

  Future<void> signIn(String token, User user) async {
    state = Session(token, user);
    await _store.write(_key, jsonEncode({'token': token, 'user': user.toJson()}));
  }

  Future<void> signOut({bool callServer = true}) async {
    final current = state;
    state = null;
    await _store.clear(_key);
    if (callServer && current != null) {
      try {
        await ApiClient(ref.read(serverUrlProvider), current.token).logout();
      } catch (_) {}
    }
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, Session?>(SessionNotifier.new);

// ---------------------------------------------------------------------------
// API, live feed, reference data
// ---------------------------------------------------------------------------
final apiProvider = Provider<ApiClient>(
    (ref) => ApiClient(ref.watch(serverUrlProvider), ref.watch(sessionProvider.select((s) => s?.token))));

final liveFeedProvider = Provider<LiveFeed>((ref) {
  final base = Uri.parse(ref.watch(serverUrlProvider));
  final token = ref.watch(sessionProvider.select((s) => s?.token));
  final uri = base.replace(
    scheme: base.scheme == 'https' ? 'wss' : 'ws',
    path: '/ws/feed',
    queryParameters: token == null ? null : {'token': token},
  );
  final feed = LiveFeed(uri);
  ref.onDispose(feed.dispose);
  return feed;
});

final liveEventsProvider = StreamProvider<LiveEvent>((ref) => ref.watch(liveFeedProvider).events);

final metaProvider = FutureProvider<Meta>((ref) => ref.watch(apiProvider).meta());
