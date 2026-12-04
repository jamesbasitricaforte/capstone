import 'package:flutter_test/flutter_test.dart';
import 'package:project_rescue/data/admin_authorization.dart';

void main() {
  group('initial Super Admin allowlist', () {
    test('requires the exact allowlisted email and a verified token claim', () {
      expect(
        isInitialSuperAdmin(
          email: 'jamesbasitricaforte@gmail.com',
          emailVerifiedClaim: true,
        ),
        isTrue,
      );
      expect(
        isInitialSuperAdmin(
          email: 'jamesbasitricaforte@gmail.com',
          emailVerifiedClaim: false,
        ),
        isFalse,
      );
      expect(
        isInitialSuperAdmin(
          email: 'JAMESBASITRICAFORTE@gmail.com',
          emailVerifiedClaim: true,
        ),
        isFalse,
      );
    });
  });
}
