import 'api/models.dart';
import 'i18n/i18n.dart';

/// Privacy helpers. Screens must show referrers and chat senders only through these.

/// "مجهول · role" / "Anonymous · role" for anonymous referrers, otherwise the display name.
/// For anonymous referrers the name is ignored even if the server sent one.
String referrerLabel(PublicReferrer r, I18n i18n) {
  if (r.anonymous) {
    final role = r.roleTitle?.trim() ?? '';
    return role.isEmpty ? i18n.t('opp.anonymous') : '${i18n.t('opp.anonymous')} · $role';
  }
  return r.displayName;
}

/// Photo to show, or null. Never for anonymous referrers.
int? referrerPhotoId(PublicReferrer r) => r.anonymous ? null : r.photoFileId;

/// LinkedIn to show, or null. Never for anonymous referrers.
String? referrerLinkedin(PublicReferrer r) => r.anonymous ? null : r.linkedinUrl;

/// Who wrote a chat message, from the message's role only (no user ids exist on the client).
String chatSenderLabel(ChatMessage m, I18n i18n) {
  if (m.mine) return i18n.t('chat.you');
  return switch (m.senderRole) {
    ActorType.admin || ActorType.system => i18n.t('chat.platform'),
    ActorType.candidate => i18n.t('actor.CANDIDATE'),
    ActorType.referrer => i18n.t('actor.REFERRER'),
  };
}
