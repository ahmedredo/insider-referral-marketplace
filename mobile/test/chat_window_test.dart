import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/features/chat/chat_screen.dart' show chatLive;

RequestView req(String status, {DateTime? openUntil}) => RequestView.fromJson({
  'id': 4,
  'status': status,
  'opportunity': {'id': 1, 'title': 'Backend Engineer'},
  'offerId': 1,
  'price': 300,
  if (openUntil != null) 'chatOpenUntil': openUntil.toUtc().toIso8601String(),
});

void main() {
  test('the chat is open while the request is live, and after completion until the server says', () {
    expect(chatLive(req('REFERRED')), isTrue);
    expect(chatLive(req('REQUESTED')), isFalse);
    expect(chatLive(req('COMPLETED')), isFalse, reason: 'no window: closed');
    expect(chatLive(req('COMPLETED', openUntil: DateTime.now().add(const Duration(days: 3)))), isTrue);
    expect(chatLive(req('COMPLETED', openUntil: DateTime.now().subtract(const Duration(minutes: 1)))), isFalse);
  });
}
