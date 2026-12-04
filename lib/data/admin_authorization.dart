import 'package:firebase_auth/firebase_auth.dart';

const initialSuperAdminEmail = 'jamesbasitricaforte@gmail.com';
const initialSuperAdminName = 'James Michael Ricaforte';
const initialSuperAdminRole = 'super_admin';

bool isInitialSuperAdmin({
  required String? email,
  required Object? emailVerifiedClaim,
}) => email?.trim() == initialSuperAdminEmail && emailVerifiedClaim == true;

Future<bool> hasSuperAdminAccess(User user) async {
  final token = await user.getIdTokenResult(true);
  return isInitialSuperAdmin(
    email: user.email,
    emailVerifiedClaim: token.claims?['email_verified'],
  );
}
