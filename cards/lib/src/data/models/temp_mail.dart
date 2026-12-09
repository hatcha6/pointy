import '../../core/mail_text.dart';
import '../../core/otp.dart';

/// A throwaway mailbox at mail.tm, as this phone holds it. The password and
/// token never leave the phone: mail.tm is called directly, never through
/// the relay (its terms forbid proxying it, and its limit is per address).
class MailBox {
  const MailBox({
    required this.id,
    required this.address,
    required this.password,
    required this.token,
    required this.createdAt,
    required this.expiresAt,
    this.ended = false,
  });

  /// How long a box lives before the app deletes it.
  static const lifetime = Duration(hours: 1);

  final String id;
  final String address;
  final String password;
  final String token;
  final DateTime createdAt;
  final DateTime expiresAt;

  /// Its time is up (or it was replaced) but mail.tm has not yet confirmed
  /// the deletion: the app tries again until it does.
  final bool ended;

  bool expiredAt(DateTime now) => !now.isBefore(expiresAt);

  MailBox copyWith({String? token, bool? ended}) => MailBox(
    id: id,
    address: address,
    password: password,
    token: token ?? this.token,
    createdAt: createdAt,
    expiresAt: expiresAt,
    ended: ended ?? this.ended,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'address': address,
    'password': password,
    'token': token,
    'created_at': createdAt.toUtc().toIso8601String(),
    'expires_at': expiresAt.toUtc().toIso8601String(),
    'ended': ended,
  };

  factory MailBox.fromJson(Map<String, dynamic> json) => MailBox(
    id: json['id'] as String,
    address: json['address'] as String,
    password: json['password'] as String,
    token: json['token'] as String? ?? '',
    createdAt: DateTime.parse(json['created_at'] as String),
    expiresAt: DateTime.parse(json['expires_at'] as String),
    ended: json['ended'] as bool? ?? false,
  );
}

/// Who a mail is from.
class MailSender {
  const MailSender({required this.name, required this.address});

  factory MailSender.fromJson(Object? json) {
    final map = json is Map ? json : const {};
    return MailSender(
      name: (map['name'] as String? ?? '').trim(),
      address: (map['address'] as String? ?? '').trim(),
    );
  }

  final String name;
  final String address;

  /// The sender's site: `security@mail.instagram.com` → `instagram.com`.
  String get site {
    final at = address.lastIndexOf('@');
    return at < 0 ? '' : siteOf(address.substring(at + 1));
  }

  /// What the inbox calls them: their own name, else their site's
  /// (`discord.com` → `Discord`).
  String get display {
    if (name.isNotEmpty) {
      return name.replaceAll(RegExp(r'^"|"$'), '');
    }
    final first = site.split('.').first;
    if (first.isEmpty) {
      return address;
    }
    return first[0].toUpperCase() + first.substring(1);
  }
}

/// One mail as the inbox lists it.
class MailSummary {
  MailSummary({
    required this.id,
    required this.from,
    required this.subject,
    required this.intro,
    required this.receivedAt,
    this.hasAttachments = false,
  });

  factory MailSummary.fromJson(Map<String, dynamic> json) => MailSummary(
    id: json['id'] as String,
    from: MailSender.fromJson(json['from']),
    subject: (json['subject'] as String? ?? '').trim(),
    intro: (json['intro'] as String? ?? '').trim(),
    receivedAt:
        DateTime.tryParse(json['createdAt'] as String? ?? '')?.toLocal() ??
        DateTime.now(),
    hasAttachments: json['hasAttachments'] as bool? ?? false,
  );

  final String id;
  final MailSender from;
  final String subject;

  /// The first words of its text, as mail.tm cuts them.
  final String intro;
  final DateTime receivedAt;
  final bool hasAttachments;

  /// The code, when the subject or the first words carry one: shown (and
  /// copied) from the inbox, before the mail is even opened.
  late final String? code = findOtp(subject, intro);
}

/// One mail, read whole.
class MailMessage {
  MailMessage({required this.summary, required this.body});

  factory MailMessage.fromJson(MailSummary summary, Map<String, dynamic> json) {
    final html = json['html'];
    return MailMessage(
      summary: summary,
      body: MailText.from(
        text: json['text'] as String? ?? '',
        html: html is List ? [for (final part in html) '$part'] : const [],
      ),
    );
  }

  final MailSummary summary;
  final MailText body;

  /// The code, read from the subject and then the whole text.
  late final String? code = findOtp(summary.subject, body.text);
}
