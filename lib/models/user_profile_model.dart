class UserProfileModel {
  const UserProfileModel({
    required this.signedIn,
    this.name,
    this.email,
    this.avatarUrl,
    this.handle,
  });

  final bool signedIn;
  final String? name;
  final String? email;
  final String? avatarUrl;
  final String? handle;

  static const guest = UserProfileModel(signedIn: false);

  String get displayName {
    if (!signedIn) return 'Guest';
    final value = name?.trim();
    if (value == null || value.isEmpty) return 'Signed in';
    return value;
  }

  String get subtitle {
    if (!signedIn) return 'Not signed in';
    final parts = <String>[];
    final handleText = handle?.trim();
    final emailText = email?.trim();
    if (handleText != null && handleText.isNotEmpty) parts.add(handleText);
    if (emailText != null && emailText.isNotEmpty && emailText != handleText) {
      parts.add(emailText);
    }
    if (parts.isEmpty) return 'Session on this device';
    return parts.join(' · ');
  }

  Map<String, String> toCache() {
    return {
      'name': name ?? '',
      'email': email ?? '',
      'handle': handle ?? '',
      'avatarUrl': avatarUrl ?? '',
    };
  }

  static UserProfileModel? fromCache(Map<String, dynamic> json) {
    final name = _blank(json['name']);
    final email = _blank(json['email']);
    final handle = _blank(json['handle']);
    final avatarUrl = _blank(json['avatarUrl']);
    if (name == null && email == null && handle == null && avatarUrl == null) {
      return null;
    }
    return UserProfileModel(
      signedIn: true,
      name: name,
      email: email,
      handle: handle,
      avatarUrl: avatarUrl,
    );
  }

  static String? _blank(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
