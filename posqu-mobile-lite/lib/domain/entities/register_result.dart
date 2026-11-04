/// Hasil pendaftaran tenant baru (POST /auth/register-tenant).
class RegisterResult {
  final String tenantId;
  final bool verificationEmailSent;

  const RegisterResult({
    required this.tenantId,
    required this.verificationEmailSent,
  });
}
