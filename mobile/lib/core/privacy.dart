import 'api/models.dart';
import 'i18n/i18n.dart';

/// Privacy helpers. Screens must show referrers and chat senders only through these.

/// The display name. For anonymous referrers that is their nickname ("Ginger Cat"); older profiles without one
/// (the server then sends "Anonymous …") show "مجهول · role" / "Anonymous · role". Same rule as the website.
String referrerLabel(PublicReferrer r, I18n i18n) {
  final name = r.displayName.trim();
  if (!r.anonymous) return name;
  if (name.isNotEmpty && !name.startsWith('Anonymous ')) return name;
  final role = r.roleTitle?.trim() ?? '';
  return role.isEmpty ? i18n.t('opp.anonymous') : '${i18n.t('opp.anonymous')} · $role';
}

/// Photo to show, or null. For anonymous referrers the server sends their nickname picture, never their real one.
int? referrerPhotoId(PublicReferrer r) => r.photoFileId;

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
