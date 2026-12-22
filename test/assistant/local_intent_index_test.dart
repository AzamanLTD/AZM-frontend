import 'package:flutter_test/flutter_test.dart';
import 'package:azaman/assistant/assistant_actions.dart';
import 'package:azaman/assistant/local_intent_index.dart';

void main() {
  final home = assistantPageFor('/home');
  test('local suggestions survive different word order and filler words', () {
    const examples = {
      'can I get a tasty something please':
          '/business-market?category=FOOD_BEVERAGE',
      'household items to buy': '/business-market?category=RETAIL',
      'sleep in a place near me': '/business-market?category=HOSPITALITY',
      'tomorrow I need to travel': '/marketplace/transit',
      'where can I fill up my car': '/business-market',
      'show me the roster for duty': '/worker/shifts',
      'vacation request please': '/worker/time-off',
    };
    for (final e in examples.entries) {
      expect(matchAssistantAction(e.key, home)?.path, e.value, reason: e.key);
    }
  });
  test('ambiguous and unknown requests stay unresolved', () {
    final index = LocalIntentIndex({
      'first': ['ride home'],
      'second': ['ride home'],
    });
    expect(index.suggest('ride home'), isNull);
    expect(index.suggest('buy unknown supplies'), isNull);
    for (final e in [
      'approve vacation request',
      'send 200 to Ama',
      'do not refuel',
      'delete roster',
      'tomorrow',
      'who am I',
    ]) {
      expect(matchAssistantAction(e, home), isNull, reason: e);
    }
  });
}
