import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:frontend/services/auth_api_client.dart';

void main() {
  const uri = 'https://phonebook-five-umber.vercel.app/api/login';

  test('retries once after a connection-establishment failure', () async {
    var calls = 0;
    final client = AuthApiClient(
      client: MockClient((request) async {
        calls++;
        if (calls == 1) {
          throw http.ClientException('Failed host lookup', request.url);
        }
        return http.Response('{"success":false}', 422);
      }),
    );

    final response = await client.postJson(
      Uri.parse(uri),
      body: const {'email': 'test@example.invalid', 'password': 'wrong'},
    );

    expect(response.statusCode, 422);
    expect(calls, 2);
  });

  test('does not retry HTTP errors or ambiguous connection failures', () async {
    var calls = 0;
    final client = AuthApiClient(
      client: MockClient((request) async {
        calls++;
        return http.Response('{"success":false}', 503);
      }),
    );

    final response = await client.postJson(
      Uri.parse(uri),
      body: const {'email': 'test@example.invalid', 'password': 'wrong'},
    );

    expect(response.statusCode, 503);
    expect(calls, 1);
    expect(AuthApiClient.isSafeToRetry('Connection reset by peer'), isFalse);
  });

  test('does not retry a timed-out request', () async {
    var calls = 0;
    final client = AuthApiClient(
      client: MockClient((request) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 50));
        return http.Response('{"success":true}', 200);
      }),
    );

    await expectLater(
      client.postJson(
        Uri.parse(uri),
        body: const {'email': 'test@example.invalid', 'password': 'secret'},
        timeout: const Duration(milliseconds: 10),
      ),
      throwsA(isA<TimeoutException>()),
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(calls, 1);
  });
}
