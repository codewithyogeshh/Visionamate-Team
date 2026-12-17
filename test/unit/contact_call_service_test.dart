import 'package:flutter_test/flutter_test.dart';
import 'package:visionmate/core/speech/contact_call_service.dart';

void main() {
  group('contactNameMatches Tests', () {
    test('Matches exact name ignoring case and extra spaces', () {
      expect(contactNameMatches('Rahul Sharma', 'rahul sharma'), isTrue);
      expect(contactNameMatches('  Rahul   Sharma ', 'Rahul Sharma'), isTrue);
      expect(contactNameMatches('राम', ' राम '), isTrue);
    });

    test('Rejects partial or different names', () {
      expect(contactNameMatches('Rahul Sharma', 'Rahul'), isFalse);
      expect(contactNameMatches('Rahul Sharma', 'Rahul Sh'), isFalse);
      expect(contactNameMatches('Rahul Sharma', 'Rahul Verma'), isFalse);
      expect(contactNameMatches('Rahul Sharma', 'ram'), isFalse);
      expect(contactNameMatches('Rahul Sharma', ''), isFalse);
    });
  });
}
