import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class AuthApiClient {
  AuthApiClient({http.Client? client}) : _client = client ?? http.Client();

  static final AuthApiClient instance = AuthApiClient();

  final http.Client _client;

  Future<http.Response> postJson(
    Uri uri, {
    required Map<String, dynamic> body,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    var retries = 0;
    while (true) {
      try {
        return await _client
            .post(
              uri,
              headers: const {
                'Accept': 'application/json',
                'Content-Type': 'application/json',
              },
              body: jsonEncode(body),
            )
            .timeout(timeout);
      } on http.ClientException catch (error) {
        if (retries >= 1 || !isSafeToRetry(error.message)) {
          rethrow;
        }
        retries++;
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
    }
  }

  void close() => _client.close();

  static bool isSafeToRetry(String message) {
    final normalized = message.toLowerCase();
    return normalized.contains('failed host lookup') ||
        normalized.contains('name or service not known') ||
        normalized.contains('temporary failure in name resolution') ||
        normalized.contains('no address associated with hostname') ||
        normalized.contains('connection refused') ||
        normalized.contains('network is unreachable') ||
        normalized.contains('no route to host');
  }

  static bool isNetworkUnavailable(String message) {
    final normalized = message.toLowerCase();
    return normalized.contains('failed host lookup') ||
        normalized.contains('name or service not known') ||
        normalized.contains('temporary failure in name resolution') ||
        normalized.contains('no address associated with hostname') ||
        normalized.contains('network is unreachable') ||
        normalized.contains('no route to host');
  }
}
