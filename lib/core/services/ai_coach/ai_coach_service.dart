import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:language_islands_app/core/models/ai_coach_models.dart';

enum AiCoachErrorCode {
  notConfigured,
  unauthorized,
  endpointUnavailable,
  networkUnreachable,
  serverError,
  invalidPayload,
}

class AiCoachException implements Exception {
  const AiCoachException(this.code, this.message);

  final AiCoachErrorCode code;
  final String message;

  @override
  String toString() => message;
}

/// Klient HTTP dla analizy AI Coach na serwerze Oracle Cloud oraz parser ręcznego planu JSON.
class AiCoachService {
  AiCoachService({http.Client? httpClient})
      : _httpClient = httpClient ?? http.Client(),
        _ownsClient = httpClient == null;

  final http.Client _httpClient;
  final bool _ownsClient;

  static const Duration _timeout = Duration(seconds: 60);

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) {
      throw const AiCoachException(
        AiCoachErrorCode.notConfigured,
        'Brak adresu serwera Oracle Cloud w Ustawieniach.',
      );
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      throw const AiCoachException(
        AiCoachErrorCode.notConfigured,
        'Nieprawidłowy adres URL serwera Oracle Cloud.',
      );
    }
    return trimmed;
  }

  /// Wysyła zanonimizowany kontekst do `POST {baseUrl}/api/coach/analyze`.
  Future<AiCoachReport> requestOracleAnalysis({
    required String baseUrl,
    required String authToken,
    required String action,
    required Map<String, dynamic> contextPayload,
  }) async {
    final normalizedUrl = _normalizeBaseUrl(baseUrl);
    final trimmedToken = authToken.trim();
    if (trimmedToken.isEmpty) {
      throw const AiCoachException(
        AiCoachErrorCode.notConfigured,
        'Brak Auth Token serwera Oracle Cloud w Ustawieniach.',
      );
    }

    final uri = Uri.parse('$normalizedUrl/api/coach/analyze');
    http.Response response;
    try {
      response = await _httpClient
          .post(
            uri,
            headers: <String, String>{
              'Authorization': 'Bearer $trimmedToken',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(<String, dynamic>{
              'action': action,
              'context': contextPayload,
            }),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const AiCoachException(
        AiCoachErrorCode.networkUnreachable,
        'Przekroczono czas oczekiwania (60 s). Sprawdź połączenie Tailscale.',
      );
    } on SocketException {
      throw const AiCoachException(
        AiCoachErrorCode.networkUnreachable,
        'Serwer Oracle Cloud jest nieosiągalny. Upewnij się, że Tailscale jest włączony.',
      );
    } on http.ClientException {
      throw const AiCoachException(
        AiCoachErrorCode.networkUnreachable,
        'Błąd połączenia z serwerem Oracle Cloud. Sprawdź Tailscale i adres URL.',
      );
    }

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const AiCoachException(
        AiCoachErrorCode.unauthorized,
        'Odrzucony Auth Token (HTTP 401/403). Sprawdź token w Ustawieniach.',
      );
    }
    if (response.statusCode == 404) {
      throw const AiCoachException(
        AiCoachErrorCode.endpointUnavailable,
        'Endpoint /api/coach/analyze nie jest jeszcze aktywny na serwerze Oracle. Użyj darmowego trybu „Kopiuj JSON + prompt” i wklej wygenerowany plan.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AiCoachException(
        AiCoachErrorCode.serverError,
        'Błąd serwera Oracle Cloud (HTTP ${response.statusCode}).',
      );
    }

    try {
      final rawBody = utf8.decode(response.bodyBytes);
      final decoded = jsonDecode(rawBody);
      if (decoded is! Map) {
        throw const FormatException('Odpowiedź serwera nie jest obiektem JSON.');
      }
      final map = Map<String, dynamic>.from(decoded);

      NextSessionPlan? plan;
      if (map['nextSessionPlan'] is Map) {
        plan = NextSessionPlan.fromMap(
          Map<String, dynamic>.from(map['nextSessionPlan'] as Map),
        );
      } else if (map['summaryMarkdown'] is String) {
        try {
          plan = NextSessionPlan.parseFromRawText(
            map['summaryMarkdown'] as String,
          );
        } catch (_) {}
      }

      final summary = (contextPayload['summary'] is Map)
          ? Map<String, dynamic>.from(contextPayload['summary'] as Map)
          : const <String, dynamic>{};
      final sessionsCount = (summary['sessionsCount'] is num)
          ? (summary['sessionsCount'] as num).toInt()
          : 0;
      final regressionsCount =
          ((summary['masteryLossesCount'] is num)
                  ? (summary['masteryLossesCount'] as num).toInt()
                  : 0) +
              ((summary['otherRegressionsCount'] is num)
                  ? (summary['otherRegressionsCount'] as num).toInt()
                  : 0);

      final findings = (map['keyFindings'] is List)
          ? (map['keyFindings'] as List)
              .map((e) => e?.toString().trim() ?? '')
              .where((e) => e.isNotEmpty)
              .toList()
          : const <String>[];

      return AiCoachReport(
        id: 'rep_${DateTime.now().microsecondsSinceEpoch}',
        createdAt: DateTime.now().toUtc(),
        reportType: action == 'next_session_plan'
            ? 'next_session_plan'
            : 'dynamics_report',
        source: 'oracle_omniroute',
        summaryMarkdown:
            (map['summaryMarkdown'] ?? map['summary'] ?? '').toString().trim(),
        keyFindings: findings,
        nextSessionPlan: plan,
        regressionsAnalyzed: regressionsCount,
        sessionsAnalyzed: sessionsCount,
      );
    } on AiCoachException {
      rethrow;
    } catch (e) {
      throw AiCoachException(
        AiCoachErrorCode.invalidPayload,
        'Nie udało się sparsować odpowiedzi AI Coach: $e',
      );
    }
  }

  /// Parsuje ręcznie wklejony plan JSON (obsługuje markdown ```json``` i obiekt zagnieżdżony).
  NextSessionPlan parseImportedPlanJson(String rawInput) {
    try {
      return NextSessionPlan.parseFromRawText(rawInput);
    } on FormatException catch (e) {
      throw AiCoachException(AiCoachErrorCode.invalidPayload, e.message);
    }
  }
}
