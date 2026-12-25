import 'dart:async';
import 'dart:convert';

import 'package:docket/features/tickets/data/api_session_store.dart';
import 'package:docket/features/tickets/data/docket_api_client.dart';
import 'package:docket/features/tickets/domain/calendar_import.dart';
import 'package:docket/features/tickets/domain/pass_ingest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const Map<String, dynamic> _user = <String, dynamic>{
  'id': 'user-1',
  'publicId': '1001',
  'displayName': 'Sam',
};

/// Mirrors the server's `AuthService.Refresh`: a refresh revokes the token it
/// was given, and presenting a revoked token revokes the whole account.
class _RotatingServer {
  int _issued = 1;
  final Set<String> _liveAccess = <String>{'access-1'};
  final Set<String> _liveRefresh = <String>{'refresh-1'};
  final List<String> refreshCalls = <String>[];
  final List<http.Request> requests = <http.Request>[];
  bool revokedAll = false;

  /// Overrides the response to an authorized request.
  Future<http.Response?> Function(http.Request request)? onAuthorized;

  /// Holds a rejection or a refresh back until the test lets it go.
  Future<void> Function(http.Request request)? beforeReply;

  bool isLive(ApiTokens? tokens) =>
      tokens != null &&
      _liveAccess.contains(tokens.accessToken) &&
      _liveRefresh.contains(tokens.refreshToken);

  void expireAccess() => _liveAccess.clear();

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);
    if (request.url.path == '/v1/auth/refresh') {
      final String token =
          (jsonDecode(request.body) as Map)['refreshToken'] as String;
      refreshCalls.add(token);
      if (!_liveRefresh.remove(token)) {
        revokedAll = true;
        _liveRefresh.clear();
        return http.Response('{"error":"unauthorized"}', 401);
      }
      _issued++;
      _liveAccess.add('access-$_issued');
      _liveRefresh.add('refresh-$_issued');
      final http.Response rotated = http.Response(
        jsonEncode(<String, dynamic>{
          'user': _user,
          'accessToken': 'access-$_issued',
          'refreshToken': 'refresh-$_issued',
        }),
        200,
      );
      await beforeReply?.call(request);
      return rotated;
    }
    final String bearer = request.headers['Authorization']!.split(' ').last;
    if (!_liveAccess.contains(bearer)) {
      await beforeReply?.call(request);
      return http.Response('{"error":"unauthorized"}', 401);
    }
    return await onAuthorized?.call(request) ??
        switch (request.url.path) {
          '/v1/me' => http.Response(jsonEncode(_user), 200),
          '/v1/passes' => http.Response('{"items":[]}', 200),
          '/tickets/extract' => http.Response('{"id":"ticket-1"}', 200),
          _ => http.Response('{}', 200),
        };
  }
}

/// Secure storage is a platform call, so give reads and writes a real gap in
/// which another request can run.
class _SlowStore extends ApiSessionStore {
  _SlowStore() : super.memory();

  @override
  Future<StoredApiSession?> readSession() async {
    final StoredApiSession? value = await super.readSession();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return value;
  }
}

Future<(DocketApiClient, ApiSessionStore)> _client(
  Future<http.Response> Function(http.Request request) handler, {
  ApiSessionStore? store,
}) async {
  final ApiSessionStore session = store ?? ApiSessionStore.memory();
  await session.write(
    const ApiTokens(accessToken: 'access-1', refreshToken: 'refresh-1'),
    user: ApiUser.fromJson(_user),
  );
  return (
    DocketApiClient(
      baseUrl: 'https://api.test',
      session: session,
      httpClient: MockClient(handler),
    ),
    session,
  );
}

Matcher _ingestError(PassIngestCode code, String message) => throwsA(
  isA<PassIngestException>()
      .having((PassIngestException e) => e.code, 'code', code)
      .having((PassIngestException e) => e.message, 'message', message),
);

void main() {
  group('token refresh', () {
    test('concurrent 401s share one refresh and keep the session', () async {
      final _RotatingServer server = _RotatingServer()..expireAccess();
      final (DocketApiClient api, ApiSessionStore store) = await _client(
        server.handle,
        store: _SlowStore(),
      );

      final (passes, user) = await (api.fetchPasses(), api.fetchMe()).wait;

      expect(passes.items, isEmpty);
      expect(user.displayName, 'Sam');
      expect(server.refreshCalls, <String>['refresh-1']);
      expect(server.revokedAll, isFalse);
      expect(server.isLive(await store.read()), isTrue);
    });

    test('a 401 that lands after the rotation reuses its tokens', () async {
      final _RotatingServer server = _RotatingServer()..expireAccess();
      final Completer<void> late = Completer<void>();
      server.beforeReply = (http.Request request) async {
        if (request.url.path == '/v1/passes') await late.future;
      };
      final (DocketApiClient api, ApiSessionStore store) = await _client(
        server.handle,
      );

      final Future<Object> passes = api.fetchPasses();
      await api.fetchMe();
      expect(server.refreshCalls, hasLength(1));
      late.complete();
      await passes;

      expect(server.refreshCalls, hasLength(1));
      expect(server.revokedAll, isFalse);
      expect(server.isLive(await store.read()), isTrue);
    });

    test('a multipart upload is rebuilt for its retry', () async {
      final _RotatingServer server = _RotatingServer()..expireAccess();
      final (DocketApiClient api, _) = await _client(server.handle);

      final String id = await api.extractFile(
        bytes: utf8.encode('ticket-bytes'),
        filename: 'ticket.pdf',
        mimeType: 'application/pdf',
        categoryHint: 'train',
      );

      expect(id, 'ticket-1');
      final List<http.Request> uploads = server.requests
          .where((http.Request r) => r.url.path == '/tickets/extract')
          .toList();
      expect(uploads, hasLength(2));
      expect(uploads.last.headers['Authorization'], 'Bearer access-2');
      for (final http.Request upload in uploads) {
        expect(upload.body, contains('ticket-bytes'));
      }
    });

    test('a profile load cannot restore the tokens it started with', () async {
      final _RotatingServer server = _RotatingServer();
      final (DocketApiClient api, ApiSessionStore store) = await _client(
        server.handle,
        store: _SlowStore(),
      );
      // The profile request succeeds, then the access token expires and a
      // second request rotates it while the profile is being stored.
      Future<Object>? passes;
      server.onAuthorized = (http.Request request) async {
        if (request.url.path != '/v1/me') return null;
        server.expireAccess();
        passes = api.fetchPasses();
        return null;
      };

      await api.fetchMe();
      await passes;

      expect(server.refreshCalls, hasLength(1));
      expect(server.isLive(await store.read()), isTrue);
    });

    test('a rejected refresh ends the session for every waiter', () async {
      final _RotatingServer server = _RotatingServer()..expireAccess();
      server._liveRefresh.clear();
      final (DocketApiClient api, ApiSessionStore store) = await _client(
        server.handle,
      );

      final Matcher expired = _ingestError(
        PassIngestCode.needsAuth,
        'Session expired. Sign in again.',
      );
      await Future.wait(<Future<void>>[
        expectLater(api.fetchPasses(), expired),
        expectLater(api.fetchMe(), expired),
      ]);

      expect(server.refreshCalls, hasLength(1));
      expect(await store.read(), isNull);
    });

    test('signing out during a refresh is not undone by it', () async {
      final _RotatingServer server = _RotatingServer()..expireAccess();
      final Completer<void> refreshed = Completer<void>();
      final Completer<void> release = Completer<void>();
      server.beforeReply = (http.Request request) async {
        if (request.url.path != '/v1/auth/refresh') return;
        refreshed.complete();
        await release.future;
      };
      final (DocketApiClient api, ApiSessionStore store) = await _client(
        server.handle,
      );

      final Future<void> passes = expectLater(
        api.fetchPasses(),
        _ingestError(
          PassIngestCode.needsAuth,
          'Session expired. Sign in again.',
        ),
      );
      await refreshed.future;
      await store.clear();
      release.complete();
      await passes;

      expect(await store.read(), isNull);
    });

    test('logout revokes the token its own retry was issued', () async {
      final _RotatingServer server = _RotatingServer()..expireAccess();
      final (DocketApiClient api, ApiSessionStore store) = await _client(
        server.handle,
      );

      await api.logout();

      expect(jsonDecode(server.requests.last.body), <String, dynamic>{
        'refreshToken': 'refresh-2',
        'all': false,
      });
      expect(await store.read(), isNull);
    });

    test('a failed account deletion keeps freshly rotated tokens', () async {
      final _RotatingServer server = _RotatingServer()..expireAccess();
      server.onAuthorized = (_) async => http.Response('', 500);
      final (DocketApiClient api, ApiSessionStore store) = await _client(
        server.handle,
      );

      await expectLater(api.deleteAccount(), throwsException);

      expect(server.refreshCalls, hasLength(1));
      expect(server.isLive(await store.read()), isTrue);
    });
  });

  group('malformed responses', () {
    for (final String body in <String>['', '[]', '<html></html>']) {
      test('"$body" fails as the request that was made', () async {
        final (DocketApiClient api, _) = await _client(
          (_) async => http.Response(body, 200),
        );
        await expectLater(
          api.fetchNotificationPreferences(),
          _ingestError(
            PassIngestCode.failed,
            'The server sent an unexpected preferences response.',
          ),
        );
        await expectLater(
          api.createFromPnr('1234567890'),
          _ingestError(
            PassIngestCode.failed,
            'The server sent an unexpected ticket response.',
          ),
        );
      });
    }

    test('error bodies keep their message, code and retry delay', () async {
      final (DocketApiClient api, _) = await _client(
        (http.Request r) async => r.url.path == '/v1/passes'
            ? http.Response('{"error":" Down for repairs. "}', 503)
            : http.Response('{"retryAfterSeconds":90}', 429),
      );
      await expectLater(
        api.fetchPasses(),
        _ingestError(PassIngestCode.failed, 'Down for repairs.'),
      );
      await expectLater(
        api.createFromPnr('1234567890'),
        _ingestError(
          PassIngestCode.rateLimited,
          'You have hit the scan limit. Try again in about 2 minutes.',
        ),
      );
      await expectLater(
        api.requestCalendarSync(),
        throwsA(
          isA<CalendarImportException>().having(
            (CalendarImportException e) => e.retryAfterSeconds,
            'retryAfterSeconds',
            90,
          ),
        ),
      );
    });
  });
}
