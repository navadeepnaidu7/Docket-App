import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../../../core/async/serial_queue.dart';
import '../application/ticket_code_scanner.dart';
import '../domain/calendar_import.dart';
import '../domain/pass_catalog.dart';
import '../domain/pass_ingest.dart';
import '../domain/pass_status.dart';
import 'api_session_store.dart';
import 'remote_pass_repository.dart';

/// HTTP surface used by [RemotePassRepository] and pass ingest.
abstract class DocketApi {
  Future<PassListResponse> fetchPasses({TicketStatus? status});

  Future<WalletPassItem?> fetchPassById(String id);

  Future<String> extractFile({
    required List<int> bytes,
    required String filename,
    required String mimeType,
    required String categoryHint,
    ScannedTicketCode? code,
    // Boarding passes after [code]: one per further flight on the document.
    List<ScannedTicketCode> moreCodes = const <ScannedTicketCode>[],
    // Completes a calendar-imported pass that lacked details, in place.
    String? attachToPassId,
  });

  Future<String> createFromPnr(String pnr);

  /// `DELETE /v1/passes/{id}`. A 404 is success — the row is already gone.
  Future<void> deletePass(String id);
}

abstract interface class TrainJourneyApi {
  Future<void> refreshTrainJourney(String id);
}

/// Google Calendar link (`/v1/integrations/google-calendar`). The app never sees a Google
/// token: it only opens the consent URL the server mints and reads status back.
abstract interface class CalendarImportApi {
  Future<CalendarConnectionStatus> fetchCalendarStatus();

  /// Returns the Google consent URL for this signed-in user.
  Future<Uri> startCalendarConnect();

  Future<CalendarConnectionStatus> requestCalendarSync();

  Future<void> disconnectCalendar();
}

class DocketApiClient implements DocketApi, TrainJourneyApi, CalendarImportApi {
  DocketApiClient({
    required this.baseUrl,
    required this.session,
    this.devIdToken = '',
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final String baseUrl;
  final ApiSessionStore session;
  final String devIdToken;
  final http.Client _http;

  static const Duration _httpTimeout = Duration(seconds: 30);
  static const String _accountFallback =
      'Could not complete the account request. Try again.';

  /// The refresh in flight, shared by every request it will unblock.
  Future<ApiTokens>? _refreshing;

  /// Runs read-then-write session updates one at a time, so none of them can
  /// put back tokens that another has just replaced.
  final SerialQueue _sessionWrites = SerialQueue();

  Future<void> registerDevice({
    required String token,
    required String timezone,
  }) async {
    await _send(
      'POST',
      '/v1/devices',
      body: {
        'token': token,
        'platform': 'android',
        'deviceLabel': 'Docket Android',
        'timezone': timezone,
      },
      fallback: _accountFallback,
    );
  }

  Future<void> unregisterDevice(String token) async {
    await _send(
      'DELETE',
      '/v1/devices',
      body: {'token': token},
      fallback: _accountFallback,
    );
  }

  Future<Map<String, dynamic>> fetchNotificationPreferences() async {
    final res = await _send(
      'GET',
      '/v1/me/notification-preferences',
      fallback: _accountFallback,
    );
    return _jsonObject(res.body, 'preferences');
  }

  Future<void> putNotificationPreferences(
    Map<String, dynamic> preferences,
  ) async {
    await _send(
      'PUT',
      '/v1/me/notification-preferences',
      body: preferences,
      fallback: _accountFallback,
    );
  }

  /// Local cleanup belongs to AuthController and runs only after a confirmed 204.
  Future<void> deleteAccount() async {
    final before = await session.readSession();
    try {
      final response = await _send(
        'DELETE',
        PassApiPaths.me,
        body: {'confirm': 'DELETE'},
        fallback: _accountFallback,
      );
      if (response.statusCode != 204) {
        throw const PassIngestException(
          PassIngestCode.failed,
          'Could not delete your account. Try again.',
        );
      }
    } catch (_) {
      // Authentication retry may clear expired credentials. Deletion failure
      // must preserve the phone's session and identity as well as its passes.
      // Tokens rotated by that retry are newer than [before] and must stay.
      if (before != null) {
        await _sessionWrites.run(() async {
          if (await session.read() != null) return;
          await session.write(
            before.tokens,
            user: before.user,
            developerSession: before.developerSession,
          );
        });
      }
      rethrow;
    }
  }

  @override
  Future<void> refreshTrainJourney(String id) async {
    await _send(
      'POST',
      '/tickets/$id/refresh',
      fallback: 'Railway details are unavailable. Please try again later.',
    );
  }

  @override
  Future<CalendarConnectionStatus> fetchCalendarStatus() async =>
      CalendarConnectionStatus.fromJson(
        _jsonObject(
          (await _calendar('GET', PassApiPaths.googleCalendar)).body,
          'calendar',
        ),
      );

  @override
  Future<Uri> startCalendarConnect() async {
    final http.Response res = await _calendar(
      'POST',
      PassApiPaths.googleCalendarConnect,
    );
    final Uri? url = Uri.tryParse(
      _jsonObject(res.body, 'calendar')['authorizationUrl']?.toString() ?? '',
    );
    // Only ever hand Google's own consent page to the browser.
    if (url == null ||
        url.scheme != 'https' ||
        url.host != 'accounts.google.com') {
      throw const CalendarImportException(
        'failed',
        'The server sent an unexpected sign-in link.',
      );
    }
    return url;
  }

  @override
  Future<CalendarConnectionStatus> requestCalendarSync() async =>
      CalendarConnectionStatus.fromJson(
        _jsonObject(
          (await _calendar('POST', PassApiPaths.googleCalendarSync)).body,
          'calendar',
        ),
      );

  @override
  Future<void> disconnectCalendar() =>
      _calendar('DELETE', PassApiPaths.googleCalendar);

  Future<http.Response> _calendar(String method, String path) async {
    final http.Response res = await _send(method, path);
    _throwIfCalendarFailed(res);
    return res;
  }

  void _throwIfCalendarFailed(http.Response res) {
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    if (res.statusCode == 401) {
      _throwIfFailed(res, fallback: '');
    }
    final Map<String, dynamic> error = _errorJson(res);
    final String code = error['code']?.toString() ?? 'failed';
    final String? message = error['error']?.toString();
    throw CalendarImportException(
      code,
      code == 'failed' && (message == null || message.isEmpty)
          ? 'Calendar request failed. Try again.'
          : calendarReasonCopy(code) == calendarReasonCopy(null)
          ? (message ?? calendarReasonCopy(null))
          : calendarReasonCopy(code),
      retryAfterSeconds: _retryAfter(res, error),
    );
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final String origin = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final Uri uri = Uri.parse('$origin$path');

    // Enforce HTTPS, allowing HTTP only for explicit loopback hosts in debug builds
    if (uri.scheme == 'http') {
      final String host = uri.host.toLowerCase();
      final bool isLoopback =
          host == 'localhost' ||
          host == '127.0.0.1' ||
          host == '10.0.2.2' ||
          host == '[::1]';
      if (!kDebugMode || !isLoopback) {
        throw const PassIngestException(
          PassIngestCode.failed,
          'API must use HTTPS in production. Use a secure origin or run a debug build with a loopback address.',
        );
      }
    }

    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: query);
  }

  @override
  Future<PassListResponse> fetchPasses({TicketStatus? status}) async {
    final http.Response res = await _send(
      'GET',
      PassApiPaths.passes,
      query: status == null ? null : {'status': status.toJson()},
      fallback: 'Could not load passes.',
    );
    if (res.bodyBytes.length < 64 * 1024) return _decodePassList(res);

    // Decode both the text and the models off the UI isolate for large
    // archives. Keep http's charset handling without sending the authenticated
    // request, client or session to the worker.
    final payload = http.Response.bytes(
      res.bodyBytes,
      res.statusCode,
      headers: {'content-type': ?res.headers['content-type']},
    );
    return compute(_decodePassList, payload, debugLabel: 'decode pass list');
  }

  static PassListResponse _decodePassList(http.Response res) =>
      PassListResponse.fromJson(_jsonObject(res.body, 'passes'));

  @override
  Future<WalletPassItem?> fetchPassById(String id) async {
    final http.Response res = await _send('GET', PassApiPaths.passById(id));
    if (res.statusCode == 404) return null;
    _throwIfFailed(res, fallback: 'Could not load that pass.');
    try {
      return walletPassItemFromJson(_jsonObject(res.body, 'pass'));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String> extractFile({
    required List<int> bytes,
    required String filename,
    required String mimeType,
    required String categoryHint,
    ScannedTicketCode? code,
    List<ScannedTicketCode> moreCodes = const <ScannedTicketCode>[],
    String? attachToPassId,
  }) async {
    // Built per attempt: a sent multipart request cannot be replayed.
    final http.Response res = await _authed((ApiTokens tokens) {
      final http.MultipartRequest req = http.MultipartRequest(
        'POST',
        _uri(PassApiPaths.extract),
      );
      req.headers.addAll(_headers(tokens));
      req.fields['category'] = categoryHint;
      if (attachToPassId != null) req.fields['attachToPassId'] = attachToPassId;
      // The code decoded on device, when there was one. Sent as fields rather
      // than folded into the file so the server stores it verbatim instead of
      // asking a model to read a bitmap it cannot read.
      if (code != null) {
        req.fields['codeFormat'] = code.format.wire;
        final String? payload = code.payload;
        final String? payloadBase64 = code.payloadBase64;
        if (payload != null) req.fields['codePayload'] = payload;
        if (payloadBase64 != null) {
          req.fields['codePayloadBase64'] = payloadBase64;
        }
      }
      // Every code, the first included, so the server can give each flight
      // of an itinerary its own boarding pass. Older servers ignore it.
      if (code != null && moreCodes.isNotEmpty) {
        req.fields['codes'] = jsonEncode(<Map<String, String>>[
          for (final ScannedTicketCode c in <ScannedTicketCode>[
            code,
            ...moreCodes,
          ])
            <String, String>{
              'format': c.format.wire,
              if (c.payload != null) 'payload': c.payload!,
              if (c.payloadBase64 != null) 'payloadBase64': c.payloadBase64!,
            },
        ]);
      }
      req.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: filename,
          contentType: MediaType.parse(mimeType),
        ),
      );
      return _dispatch(req);
    });
    _throwIfFailed(res, fallback: 'Could not read that ticket.');
    return _ticketIdFrom(res.body);
  }

  @override
  Future<void> deletePass(String id) async {
    final http.Response res = await _send('DELETE', PassApiPaths.passById(id));
    if (res.statusCode == 404) return;
    _throwIfFailed(res, fallback: 'Could not remove that pass.');
  }

  @override
  Future<String> createFromPnr(String pnr) async {
    final http.Response res = await _send(
      'POST',
      PassApiPaths.tickets,
      body: {'pnr': pnr},
      fallback: 'Could not add that PNR.',
    );
    return _ticketIdFrom(res.body);
  }

  /// Sends an authenticated request. A failed status throws [fallback], or is
  /// left to the caller when that is null.
  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
    String? fallback,
  }) async {
    final http.Response res = await _authed(
      (ApiTokens tokens) =>
          _request(method, path, tokens: tokens, query: query, body: body),
    );
    if (fallback != null) _throwIfFailed(res, fallback: fallback);
    return res;
  }

  Future<http.Response> _request(
    String method,
    String path, {
    ApiTokens? tokens,
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) {
    final http.Request req = http.Request(method, _uri(path, query))
      ..headers.addAll(_headers(tokens));
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    return _dispatch(req);
  }

  Future<http.Response> _dispatch(http.BaseRequest request) async {
    try {
      return await _http
          .send(request)
          .then(http.Response.fromStream)
          .timeout(_httpTimeout);
    } on TimeoutException {
      throw const PassIngestException(
        PassIngestCode.failed,
        'The request timed out. Check your connection and try again.',
      );
    }
  }

  Future<http.Response> _authed(
    Future<http.Response> Function(ApiTokens tokens) send,
  ) async {
    final ApiTokens tokens = await _ensureTokens();
    final http.Response res = await send(tokens);
    if (res.statusCode != 401) return res;
    return send(await _refresh(tokens));
  }

  Map<String, String> _headers(ApiTokens? tokens) => <String, String>{
    if (tokens != null) 'Authorization': 'Bearer ${tokens.accessToken}',
    'Accept': 'application/json',
  };

  Future<ApiTokens> _ensureTokens() async {
    final ApiTokens? stored = await session.read();
    if (stored != null && stored.accessToken.isNotEmpty) return stored;
    if (devIdToken.trim().isEmpty) {
      throw PassIngestException(
        PassIngestCode.needsAuth,
        kDebugMode
            ? 'Sign in first. In debug, set a dev auth token under Settings → Developer.'
            : 'Sign in with Google first.',
      );
    }
    final _AuthPayload payload = await _exchange(
      devIdToken.trim(),
      developerSession: true,
    );
    return payload.tokens;
  }

  /// Exchange a Google ID token for a Docket session.
  Future<ApiUser> loginWithGoogle(
    String idToken, {
    bool developerSession = false,
  }) async {
    final _AuthPayload payload = await _exchange(
      idToken,
      developerSession: developerSession,
    );
    return payload.user;
  }

  Future<ApiUser> fetchMe() async {
    final http.Response res = await _send(
      'GET',
      PassApiPaths.me,
      fallback: 'Could not load your account.',
    );
    final ApiUser user = ApiUser.fromJson(_jsonObject(res.body, 'account'));
    if (user.isEmpty) {
      throw const PassIngestException(
        PassIngestCode.failed,
        'The server sent an empty account.',
      );
    }
    await _sessionWrites.run(() async {
      final StoredApiSession? stored = await session.readSession();
      if (stored == null || (stored.user?.id ?? user.id) != user.id) return;
      await session.write(stored.tokens, user: user);
    });
    return user;
  }

  Future<void> logout({bool all = false}) async {
    final StoredApiSession? stored = await session.readSession();
    if (stored != null && !stored.tokens.isEmpty) {
      try {
        await _authed(
          (ApiTokens tokens) => _request(
            'POST',
            PassApiPaths.authLogout,
            tokens: tokens,
            body: {'refreshToken': tokens.refreshToken, 'all': all},
          ),
        );
      } catch (_) {
        // Local sign-out still has to happen if the server is unreachable.
      }
    }
    await _sessionWrites.run(session.clear);
  }

  Future<_AuthPayload> _exchange(
    String idToken, {
    required bool developerSession,
  }) async {
    final http.Response res = await _request(
      'POST',
      PassApiPaths.authGoogle,
      body: {'idToken': idToken, 'deviceLabel': 'docket-app'},
    );
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw const PassIngestException(
        PassIngestCode.needsAuth,
        'The server rejected the Google sign-in.',
      );
    }
    _throwIfFailed(res, fallback: 'Could not sign in to the server.');
    final _AuthPayload payload = _authPayloadFrom(res.body);
    await _sessionWrites.run(
      () => session.write(
        payload.tokens,
        user: payload.user,
        developerSession: developerSession,
      ),
    );
    return payload;
  }

  /// Replaces the [rejected] tokens once, however many requests ask.
  ///
  /// The server rotates refresh tokens and treats a second use of one as theft,
  /// revoking every session the account has. So parallel 401s must share one
  /// call, and a 401 that arrives late must pick up the tokens already stored.
  Future<ApiTokens> _refresh(ApiTokens rejected) async {
    final Future<ApiTokens>? pending = _refreshing;
    if (pending != null) {
      final ApiTokens tokens = await pending;
      if (tokens.refreshToken != rejected.refreshToken) return tokens;
    }
    return _refreshing ??= _rotate(
      rejected,
    ).whenComplete(() => _refreshing = null);
  }

  Future<ApiTokens> _rotate(ApiTokens rejected) async {
    const PassIngestException expired = PassIngestException(
      PassIngestCode.needsAuth,
      'Session expired. Sign in again.',
    );
    final ApiTokens? stored = await session.read();
    if (stored == null) throw expired;
    if (stored.refreshToken != rejected.refreshToken) return stored;

    ApiTokens? rotated;
    if (stored.refreshToken.isNotEmpty) {
      final http.Response res = await _request(
        'POST',
        PassApiPaths.authRefresh,
        body: {'refreshToken': stored.refreshToken},
      );
      if (res.statusCode != 401) {
        _throwIfFailed(res, fallback: 'Could not refresh the session.');
        rotated = _authPayloadFrom(res.body).tokens;
      }
    }
    return _sessionWrites.run(() async {
      // Signing out, or in again, while this was in flight takes precedence.
      final ApiTokens? latest = await session.read();
      if (latest == null) throw expired;
      if (latest.refreshToken != stored.refreshToken) return latest;
      if (rotated == null) {
        await session.clear();
        throw expired;
      }
      await session.write(rotated);
      return rotated;
    });
  }

  _AuthPayload _authPayloadFrom(String body) {
    final Map<String, dynamic> map = _jsonObject(body, 'auth');
    final ApiTokens tokens = ApiTokens.fromJson(map);
    if (tokens.isEmpty) {
      throw const PassIngestException(
        PassIngestCode.failed,
        'The server sent an empty session.',
      );
    }
    final Object? userRaw = map['user'];
    if (userRaw is! Map) {
      throw const PassIngestException(
        PassIngestCode.failed,
        'The server sent an auth response without a user.',
      );
    }
    final ApiUser user = ApiUser.fromJson(Map<String, dynamic>.from(userRaw));
    if (user.isEmpty) {
      throw const PassIngestException(
        PassIngestCode.failed,
        'The server sent an empty user.',
      );
    }
    return _AuthPayload(tokens: tokens, user: user);
  }

  static Map<String, dynamic> _jsonObject(String body, String what) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      // Reported below: an empty or HTML body is as unusable as a list.
    }
    if (decoded is Map<String, dynamic>) return decoded;
    throw PassIngestException(
      PassIngestCode.failed,
      'The server sent an unexpected $what response.',
    );
  }

  String _ticketIdFrom(String body) {
    final String id = _jsonObject(body, 'ticket')['id']?.toString() ?? '';
    if (id.isEmpty) {
      throw const PassIngestException(
        PassIngestCode.failed,
        'The server did not return a ticket id.',
      );
    }
    return id;
  }

  void _throwIfFailed(http.Response res, {required String fallback}) {
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    if (res.statusCode == 401) {
      throw PassIngestException(
        PassIngestCode.needsAuth,
        kDebugMode
            ? 'Sign in first. In debug, set a dev auth token under Settings → Developer.'
            : 'Sign in with Google first.',
      );
    }
    if (res.statusCode == 413) {
      throw const PassIngestException(
        PassIngestCode.fileTooLarge,
        'That file is larger than the 12 MB upload limit.',
      );
    }
    if (res.statusCode == 429) {
      throw _rateLimited(res);
    }
    final String error = _errorJson(res)['error']?.toString().trim() ?? '';
    throw PassIngestException(
      PassIngestCode.failed,
      error.isEmpty ? fallback : error,
    );
  }

  PassIngestException _rateLimited(http.Response res) {
    final Map<String, dynamic> error = _errorJson(res);
    final int? retryAfter = _retryAfter(res, error);
    final String? window = error['window']?.toString();
    final String when;
    if (retryAfter != null && retryAfter > 0) {
      final int minutes = (retryAfter / 60).ceil();
      when = minutes <= 1 ? 'in a minute' : 'in about $minutes minutes';
    } else if (window == 'day') {
      when = 'tomorrow';
    } else {
      when = 'later';
    }
    return PassIngestException(
      PassIngestCode.rateLimited,
      'You have hit the scan limit. Try again $when.',
      retryAfterSeconds: retryAfter,
      window: window,
    );
  }

  static int? _retryAfter(http.Response res, Map<String, dynamic> error) =>
      int.tryParse(res.headers['retry-after'] ?? '') ??
      num.tryParse(error['retryAfterSeconds']?.toString() ?? '')?.round();

  static Map<String, dynamic> _errorJson(http.Response res) {
    try {
      final Object? decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return const <String, dynamic>{};
  }
}

class _AuthPayload {
  const _AuthPayload({required this.tokens, required this.user});

  final ApiTokens tokens;
  final ApiUser user;
}
