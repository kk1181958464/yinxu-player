class UserDetail {
  final String nickname;
  final String pic;
  final String userid;
  final int gender;
  final bool isNew;

  const UserDetail({
    required this.nickname,
    required this.pic,
    required this.userid,
    required this.gender,
    required this.isNew,
  });
}

class AccountCandidate {
  final String userid;
  final String nickname;
  final String pic;

  const AccountCandidate({
    required this.userid,
    required this.nickname,
    required this.pic,
  });
}

class QrCheckResult {
  final int status;
  final String message;
  final String? token;
  final String? userid;
  final dynamic cookie;
  final Map<String, dynamic> raw;

  const QrCheckResult({
    required this.status,
    this.message = '',
    this.token,
    this.userid,
    this.cookie,
    required this.raw,
  });
}

class CredentialLoginResult {
  final bool choose;
  final Map<String, dynamic> data;
  final List<AccountCandidate> candidates;

  const CredentialLoginResult({
    required this.choose,
    required this.data,
    this.candidates = const [],
  });
}

class FinalizeLoginResult {
  final bool ok;
  final String? warning;

  const FinalizeLoginResult({required this.ok, this.warning});
}
