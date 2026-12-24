import 'dart:convert';

import 'package:docket/features/tickets/data/api_session_store.dart';
import 'package:docket/features/tickets/data/docket_api_client.dart';
import 'package:docket/features/tickets/domain/pass_catalog.dart';
import 'package:docket/features/tickets/domain/pass_ingest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Future<PassListResponse> _fetch(Object body) async {
  final session = ApiSessionStore.memory();
  await session.write(const ApiTokens(accessToken: 'a', refreshToken: 'r'));
  final client = DocketApiClient(
    baseUrl: 'https://api.test',
    session: session,
    httpClient: MockClient(
      (request) async => http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
        request: request,
      ),
    ),
  );
  return client.fetchPasses();
}

void main() {
  for (final count in [2, 1000]) {
    test(
      'pass list preserves order and non-ASCII fields ($count rows)',
      () async {
        final res = await _fetch({
          'updatedAt': '2030-06-24T00:00:00Z',
          'items': [
            null,
            for (var i = 0; i < count; i++)
              {
                'kind': 'movie',
                'movie': {
                  'id': 'm-$i',
                  'movieTitle': 'Amélie',
                  'cinemaName': 'मुंबई',
                },
              },
            'invalid',
          ],
        });
        expect(res.updatedAt, '2030-06-24T00:00:00Z');
        expect(res.items.map((p) => p.id), List.generate(count, (i) => 'm-$i'));
        final movie = (res.items.last as MoviePassItem).pass;
        expect(movie.movieTitle, 'Amélie');
        expect(movie.cinemaName, 'मुंबई');
      },
    );
  }
  test('large invalid envelopes still fail as a pass request', () async {
    await expectLater(
      _fetch(['x' * (64 * 1024)]),
      throwsA(
        isA<PassIngestException>().having(
          (e) => e.code,
          'code',
          PassIngestCode.failed,
        ),
      ),
    );
  });
}
