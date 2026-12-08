import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/services/ai_agent_service.dart';

void main() {
  group('AiUsageInfo', () {
    test('parses valid server usage payload', () {
      final info = AiUsageInfo.fromJson({
        'daily_limit': 30,
        'used_today': 12,
        'remaining_today': 18,
        'usage_date': '2026-12-08',
        'resets_at': '2026-12-09T00:00:00+07:00',
      });

      expect(info.dailyLimit, 30);
      expect(info.usedToday, 12);
      expect(info.remainingToday, 18);
      expect(info.isExhausted, isFalse);
      expect(info.isLow, isFalse);
      expect(info.remainingRatio, closeTo(0.6, 0.001));
      expect(info.resetsAt, isNotNull);
    });

    test('detects low and exhausted quota accurately', () {
      final low = AiUsageInfo.fromJson({
        'daily_limit': 30,
        'used_today': 25,
        'remaining_today': 5,
      });
      expect(low.isLow, isTrue);
      expect(low.isExhausted, isFalse);

      final exhausted = AiUsageInfo.fromJson({
        'daily_limit': 30,
        'used_today': 30,
        'remaining_today': 0,
      });
      expect(exhausted.isExhausted, isTrue);
      expect(exhausted.isLow, isFalse);
      expect(exhausted.remainingRatio, 0.0);
    });
  });
}
