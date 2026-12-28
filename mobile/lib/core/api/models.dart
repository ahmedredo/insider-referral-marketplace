// Typed mirror of /api/openapi.yaml (candidate + referrer side; admin stays web-only).
// Enum values use Dart names; `.wire` gives the API spelling (underReview <-> UNDER_REVIEW).

import 'dart:convert';

typedef Json = Map<String, dynamic>;

extension WireEnum on Enum {
  String get wire => name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]}').toUpperCase();
}

T _enum<T extends Enum>(List<T> values, Object? v, T fallback) => _enumN(values, v) ?? fallback;

T? _enumN<T extends Enum>(List<T> values, Object? v) {
  if (v == null) return null;
  for (final e in values) {
    if (e.wire == v) return e;
  }
  return null;
}

DateTime? _dt(Object? v) => v == null ? null : DateTime.tryParse('$v');
DateTime _dtReq(Object? v) => _dt(v) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
int _int(Object? v) => v == null ? 0 : (v as num).toInt();
int? _intN(Object? v) => v == null ? null : (v as num).toInt();
double _num(Object? v) => v == null ? 0 : (v as num).toDouble();
double? _numN(Object? v) => v == null ? null : (v as num).toDouble();
String? _str(Object? v) => v == null ? null : '$v';
List<T> _list<T>(Object? v, T Function(Json) f) => [for (final e in (v as List? ?? const [])) f(e as Json)];

Json _compact(Json m) => {
  for (final e in m.entries)
    if (e.value != null) e.key: e.value,
};

// ---------------------------------------------------------------- enums

enum Role { candidate, referrer, admin }

enum RequestStatus {
  requested,
  underReview,
  accepted,
  referred,
  interviewScheduled,
  paid,
  completed,
  rejected,
  expired,
  closedByReferrer,
  opportunityDeleted,
  notSelected,
  cancelled,

  /// A status this app version doesn't know yet.
  unknown;

  static const terminal = {rejected, expired, closedByReferrer, opportunityDeleted, notSelected, completed, cancelled};

  bool get isTerminal => terminal.contains(this);
  bool get isActive => !isTerminal && this != unknown;
}

enum RejectionReason { cvNotMatch, roleNotApplicable, cvNeedsImprovement, other }

enum ActorType { candidate, referrer, admin, system }

enum DisplayMode { public, anonymous }

enum PayoutMode { direct, platform }

enum VerificationStatus { unverified, pendingVerification, verified, verificationRejected }

/// CVs are links, never uploaded files.
enum FilePurpose { photo, proof, chatAttachment, reportAttachment }

enum OfferStatus { open, full, cleared, deleted }

enum OpportunityStatus { open, closed, deleted }

enum VerificationCodeStatus { pending, approved, rejected, superseded }

enum ProofType { referral, interview, payment, commission }

enum PaymentStatus { due, markedPaid, confirmed, payoutSent }

/// pending: no proof yet (posting blocked); proofUploaded: waiting for review (posting allowed);
/// proofRejected: an admin found a problem (posting blocked until a new proof); confirmed: done.
enum CommissionStatus { pending, proofUploaded, proofRejected, confirmed }

enum ReportReason { didNotPay, didNotRefer, fakeProfile, abuse, other, interviewDispute }

enum ReportStatus { open, dismissed, actionTaken }

enum DevicePlatform { android, ios }

/// An admin reviews every new account (name, company and photo must match LinkedIn).
enum Approval { pending, approved, rejected }

/// Sign-up step 2, independent of the email step ([Me.emailVerified]).
enum LinkedinStatus { notAdded, unverified, pending, verified, rejected }

// ---------------------------------------------------------------- auth

class Me {
  const Me({
    required this.id,
    required this.role,
    this.roles = const [],
    required this.username,
    this.email,
    this.linkedinUrl,
    this.approvalStatus = Approval.approved,
    this.approvalReason,
    this.approvalNote,
    this.emailVerified = true,
    this.hasPassword = true,
    this.googleLinked = false,
    this.appleLinked = false,
    this.linkedinStatus = LinkedinStatus.notAdded,
  });

  final int id;

  /// The role this session acts as.
  final Role role;

  /// Every role the account holds (an account can be both job seeker and referrer).
  final List<Role> roles;

  /// Sign-in name (lowercase); made from the Gmail address for Google accounts.
  final String username;

  /// Only Google accounts have one (Google confirmed it).
  final String? email;
  final String? linkedinUrl;

  /// Until approved, a job seeker can't send requests and a referrer can't post or accept.
  final Approval approvalStatus;

  /// Why the account was not approved (AccountRejectReason, e.g. NAME_MISMATCH) and the reviewer's note.
  final String? approvalReason, approvalNote;

  /// Sign-up step 1: confirmed from the emailed link (or by Google). Emails go only to confirmed addresses.
  final bool emailVerified;

  /// False for Google accounts that never set a password.
  final bool hasPassword;
  final bool googleLinked;

  /// Signs in with Apple (deleting the account then revokes the Apple sign-in too).
  final bool appleLinked;

  /// Sign-up step 2.
  final LinkedinStatus linkedinStatus;

  /// Whether the account holds [r] (older stored users only know their one role).
  bool holds(Role r) => (roles.isEmpty ? [role] : roles).contains(r);

  /// One of the two sign-up steps is still open.
  bool get setupOpen => (email != null && !emailVerified) || linkedinStatus != LinkedinStatus.verified;

  factory Me.fromJson(Json j) => Me(
    id: _int(j['id']),
    role: _enum(Role.values, j['role'], Role.candidate),
    roles: [for (final r in (j['roles'] as List? ?? const [])) ?_enumN(Role.values, r)],
    username: '${j['username'] ?? ''}',
    email: _str(j['email']),
    linkedinUrl: _str(j['linkedinUrl']),
    approvalStatus: _enum(Approval.values, j['approvalStatus'], Approval.approved),
    approvalReason: _str(j['approvalReason']),
    approvalNote: _str(j['approvalNote']),
    emailVerified: j['emailVerified'] != false,
    hasPassword: j['hasPassword'] != false,
    googleLinked: j['googleLinked'] == true,
    appleLinked: j['appleLinked'] == true,
    linkedinStatus: _enum(LinkedinStatus.values, j['linkedinStatus'], LinkedinStatus.notAdded),
  );

  Json toJson() => _compact({
    'id': id,
    'role': role.wire,
    'roles': [for (final r in roles) r.wire],
    'username': username,
    'email': email,
    'linkedinUrl': linkedinUrl,
    'approvalStatus': approvalStatus.wire,
    'approvalReason': approvalReason,
    'approvalNote': approvalNote,
    'emailVerified': emailVerified,
    'hasPassword': hasPassword,
    'googleLinked': googleLinked,
    'appleLinked': appleLinked,
    'linkedinStatus': linkedinStatus.wire,
  });

  Me copyWith({bool? emailVerified, bool? hasPassword, LinkedinStatus? linkedinStatus, String? Function()? linkedinUrl}) => Me.fromJson({
    ...toJson(),
    'emailVerified': ?emailVerified,
    'hasPassword': ?hasPassword,
    'linkedinStatus': ?linkedinStatus?.wire,
    if (linkedinUrl != null) 'linkedinUrl': linkedinUrl(),
  });
}

/// The LinkedIn step: the profile, its status and the latest check (with the code while it waits).
class LinkedinState {
  const LinkedinState({this.linkedinUrl, required this.status, this.check});

  final String? linkedinUrl;
  final LinkedinStatus status;
  final Verification? check;

  factory LinkedinState.fromJson(Json j) => LinkedinState(
    linkedinUrl: _str(j['linkedinUrl']),
    status: _enum(LinkedinStatus.values, j['status'], LinkedinStatus.notAdded),
    check: j['check'] == null ? null : Verification.fromJson(j['check'] as Json),
  );
}

class TokenResponse {
  const TokenResponse({required this.accessToken, this.refreshToken, required this.expiresIn, required this.user});

  final String accessToken;

  /// Present because we send `X-Client: mobile` (browsers get a cookie instead).
  final String? refreshToken;
  final int expiresIn;
  final Me user;

  factory TokenResponse.fromJson(Json j) => TokenResponse(
    accessToken: '${j['accessToken']}',
    refreshToken: _str(j['refreshToken']),
    expiresIn: _int(j['expiresIn']),
    user: Me.fromJson(j['user'] as Json),
  );
}

/// Sign-up step 1 (email). LinkedIn is step 2, done separately (/me/linkedin).
class RegisterRequest {
  const RegisterRequest({
    required this.username,
    required this.password,
    required this.role,
    required this.fullName,
    this.linkedinUrl,
    this.bothRoles = false,
  });

  final String username, password, fullName;
  final String? linkedinUrl;

  /// The role the account starts in.
  final Role role;

  /// Also create the other role now (look for a job and refer, from one account).
  final bool bothRoles;

  Json toJson() => _compact({
    'username': username,
    'password': password,
    'role': role.wire,
    'fullName': fullName,
    'linkedinUrl': linkedinUrl,
    if (bothRoles) 'bothRoles': true,
  });
}

/// The details that finish a Google sign-up (Google already proves the email; the username is made from it).
/// A referrer can add where they work (a company picked from the search, or a new name: the company code starts
/// right away) and appear [anonymous] under a [nickname] they pick. Referrers can always look for a job too.
class GoogleSignUp {
  const GoogleSignUp({
    required this.role,
    required this.fullName,
    this.linkedinUrl,
    this.bothRoles = false,
    this.companyId,
    this.companyName,
    this.roleTitle,
    this.showRoleTitle,
    this.anonymous = false,
    this.nickname,
  });

  final Role role;
  final String fullName;
  final String? linkedinUrl;
  final bool bothRoles;
  final int? companyId;
  final String? companyName, roleTitle, nickname;
  final bool? showRoleTitle;
  final bool anonymous;

  Json toJson() => _compact({
    'role': role.wire,
    'fullName': fullName,
    'linkedinUrl': linkedinUrl,
    if (bothRoles) 'bothRoles': true,
    'companyId': companyId,
    'companyName': companyId == null ? companyName : null,
    'roleTitle': roleTitle,
    'showRoleTitle': showRoleTitle,
    if (role == Role.referrer) 'anonymous': anonymous,
    'nickname': anonymous ? nickname : null,
  });
}

// ---------------------------------------------------------------- profiles

class CandidateProfile {
  const CandidateProfile({required this.userId, required this.fullName, this.photoFileId, this.cvs = const [], required this.pointsBalance});

  final int userId;
  final String fullName;

  /// The job seeker's photo; referrers see it on their requests.
  final int? photoFileId;

  /// Links to the job seeker's CVs (up to [Cv.max]); one is picked for each request.
  final List<Cv> cvs;
  final int pointsBalance;

  factory CandidateProfile.fromJson(Json j) => CandidateProfile(
    userId: _int(j['userId']),
    fullName: '${j['fullName'] ?? ''}',
    photoFileId: _intN(j['photoFileId']),
    cvs: _list(j['cvs'], Cv.fromJson),
    pointsBalance: _int(j['pointsBalance']),
  );
}

/// A named link to a CV (e.g. a Google Drive share link), like "Backend Engineer".
class Cv {
  const Cv({required this.id, required this.label, required this.url, this.createdAt});

  /// The server keeps up to 5 (CV_LIMIT).
  static const max = 5;

  final int id;
  final String label, url;
  final DateTime? createdAt;

  factory Cv.fromJson(Json j) =>
      Cv(id: _int(j['id']), label: '${j['label'] ?? ''}', url: '${j['url'] ?? ''}', createdAt: _dt(j['createdAt']));
}

/// A job alert. Every part that is set must match; at least a field (or specialization), industry, company or
/// keyword is set.
class Interest {
  const Interest({this.field, this.specialization, this.industry, this.companyId, this.seniority, this.location, this.keyword});

  /// Codes from GET /taxonomy; a specialization implies its field.
  final String? field, specialization, industry;
  final int? companyId;
  final String? seniority;
  final String? location;

  /// A technology or keyword (Java, React, C#), matched as a whole word in the title and description.
  final String? keyword;

  /// Only a company is set: "follow this company".
  bool get companyOnly =>
      companyId != null &&
      field == null &&
      specialization == null &&
      industry == null &&
      seniority == null &&
      location == null &&
      keyword == null;

  factory Interest.fromJson(Json j) => Interest(
    field: _str(j['field']),
    specialization: _str(j['specialization']),
    industry: _str(j['industry']),
    companyId: _intN(j['companyId']),
    seniority: _str(j['seniority']),
    location: _str(j['location']),
    keyword: _str(j['keyword']),
  );

  Json toJson() => _compact({
    'field': field,
    'specialization': specialization,
    'industry': industry,
    'companyId': companyId,
    'seniority': seniority,
    'location': location,
    'keyword': keyword,
  });
}

class PointsBalance {
  const PointsBalance({required this.balance, required this.dailyAllowance, this.nextResetAt, this.locked = false, this.lockedRequestId, this.lockReason});

  final int balance;
  final int dailyAllowance;
  final DateTime? nextResetAt;

  /// True while an interview is waiting for the seeker's payment: the balance reads 0 until they pay.
  final bool locked;

  /// The request whose payment unlocks the points.
  final int? lockedRequestId;

  /// PAYMENT (an interview to confirm or pay) or STATUS_CHECK (an unanswered "Any news from the company?").
  final String? lockReason;

  bool get lockedByQuestion => locked && lockReason == 'STATUS_CHECK';

  factory PointsBalance.fromJson(Json j) => PointsBalance(
    balance: _int(j['balance']),
    dailyAllowance: _int(j['dailyAllowance']),
    nextResetAt: _dt(j['nextResetAt']),
    locked: j['locked'] == true,
    lockedRequestId: _intN(j['lockedRequestId']),
    lockReason: j['lockReason'] as String?,
  );
}

class ReferrerStats {
  const ReferrerStats({
    this.requestsAccepted = 0,
    this.referralsSent = 0,
    this.reachedInterview = 0,
    this.interviewRate,
    this.expiredWithoutAction = 0,
    this.avgResponseMinutes,
  });

  final int requestsAccepted, referralsSent, reachedInterview, expiredWithoutAction;
  final double? interviewRate;
  final int? avgResponseMinutes;

  factory ReferrerStats.fromJson(Json? j) => j == null
      ? const ReferrerStats()
      : ReferrerStats(
          requestsAccepted: _int(j['requestsAccepted']),
          referralsSent: _int(j['referralsSent']),
          reachedInterview: _int(j['reachedInterview']),
          interviewRate: _numN(j['interviewRate']),
          expiredWithoutAction: _int(j['expiredWithoutAction']),
          avgResponseMinutes: _intN(j['avgResponseMinutes']),
        );
}

/// How candidates see a referrer. Render it only through `referrerLabel` / the privacy helpers,
/// which ignore name, photo and LinkedIn when [anonymous] is true.
class PublicReferrer {
  const PublicReferrer({
    required this.displayName,
    required this.anonymous,
    this.companyName,
    this.roleTitle,
    this.photoFileId,
    this.linkedinUrl,
    this.verifiedProfile = false,
    this.verifiedEmployee = false,
    this.stats = const ReferrerStats(),
  });

  final String displayName;
  final bool anonymous;
  final String? companyName, roleTitle, linkedinUrl;
  final int? photoFileId;
  final bool verifiedProfile, verifiedEmployee;
  final ReferrerStats stats;

  factory PublicReferrer.fromJson(Json? j) {
    if (j == null) return const PublicReferrer(displayName: '', anonymous: true);
    return PublicReferrer(
      displayName: '${j['displayName'] ?? ''}',
      // anything but an explicit `false` is treated as anonymous
      anonymous: j['anonymous'] != false,
      companyName: _str(j['companyName']),
      roleTitle: _str(j['roleTitle']),
      photoFileId: _intN(j['photoFileId']),
      linkedinUrl: _str(j['linkedinUrl']),
      verifiedProfile: j['verifiedProfile'] == true,
      verifiedEmployee: j['verifiedEmployee'] == true,
      stats: ReferrerStats.fromJson(j['stats'] as Json?),
    );
  }
}

class ReferrerProfile {
  const ReferrerProfile({
    required this.userId,
    required this.fullName,
    this.photoFileId,
    this.companyId,
    this.companyName,
    this.roleTitle,
    required this.displayMode,
    required this.verificationStatus,
    required this.payoutMode,
    this.instapayNumber,
    this.instapayName,
    this.nickname,
    this.nickPhotoFileId,
    this.showRoleTitle = true,
    this.stats = const ReferrerStats(),
  });

  final int userId;
  final String fullName;
  final int? photoFileId, companyId, nickPhotoFileId;
  final String? companyName, roleTitle, instapayNumber;

  /// As InstaPay shows it ("AHMED R**** J****"); required with DIRECT payout.
  final String? instapayName;

  /// The unique name shown while [displayMode] is anonymous ("Ginger Cat").
  final String? nickname;

  /// Show the job title to job seekers; off: they see only the company.
  final bool showRoleTitle;
  final DisplayMode displayMode;
  final VerificationStatus verificationStatus;
  final PayoutMode payoutMode;
  final ReferrerStats stats;

  bool get verified => verificationStatus == VerificationStatus.verified;

  factory ReferrerProfile.fromJson(Json j) => ReferrerProfile(
    userId: _int(j['userId']),
    fullName: '${j['fullName'] ?? ''}',
    photoFileId: _intN(j['photoFileId']),
    companyId: _intN(j['companyId']),
    companyName: _str(j['companyName']),
    roleTitle: _str(j['roleTitle']),
    displayMode: _enum(DisplayMode.values, j['displayMode'], DisplayMode.anonymous),
    verificationStatus: _enum(VerificationStatus.values, j['verificationStatus'], VerificationStatus.unverified),
    payoutMode: _enum(PayoutMode.values, j['payoutMode'], PayoutMode.direct),
    instapayNumber: _str(j['instapayNumber']),
    instapayName: _str(j['instapayName']),
    nickname: _str(j['nickname']),
    nickPhotoFileId: _intN(j['nickPhotoFileId']),
    showRoleTitle: j['showRoleTitle'] != false,
    stats: ReferrerStats.fromJson(j['stats'] as Json?),
  );
}

class UpdateReferrerProfile {
  const UpdateReferrerProfile({
    this.fullName,
    this.photoFileId,
    this.nickPhotoFileId,
    this.displayMode,
    this.payoutMode,
    this.instapayNumber,
    this.instapayName,
    this.nickname,
    this.showRoleTitle,
  });

  final String? fullName, instapayNumber, instapayName, nickname;
  final int? photoFileId, nickPhotoFileId;
  final DisplayMode? displayMode;
  final PayoutMode? payoutMode;
  final bool? showRoleTitle;

  Json toJson() => _compact({
    'fullName': fullName,
    'photoFileId': photoFileId,
    'nickPhotoFileId': nickPhotoFileId,
    'displayMode': displayMode?.wire,
    'payoutMode': payoutMode?.wire,
    'instapayNumber': instapayNumber,
    'instapayName': instapayName,
    'nickname': nickname,
    'showRoleTitle': showRoleTitle,
  });
}

class PayoutPreview {
  const PayoutPreview({
    required this.price,
    required this.directCommissionPct,
    required this.directNet,
    required this.platformCommissionPct,
    required this.platformNet,
    this.maxPrice,
  });

  final double price, directCommissionPct, directNet, platformCommissionPct, platformNet;

  /// The highest fee the admins allow (null from an older server); 0, a free referral, is always allowed.
  final double? maxPrice;

  factory PayoutPreview.fromJson(Json j) => PayoutPreview(
    price: _num(j['price']),
    directCommissionPct: _num(j['directCommissionPct']),
    directNet: _num(j['directNet']),
    platformCommissionPct: _num(j['platformCommissionPct']),
    platformNet: _num(j['platformNet']),
    maxPrice: j['maxPrice'] == null ? null : _num(j['maxPrice']),
  );
}

// ---------------------------------------------------------------- files, companies, verification

class FileInfo {
  const FileInfo({required this.id, required this.purpose, required this.originalName, required this.mime, required this.size});

  final int id;
  final FilePurpose purpose;
  final String originalName, mime;
  final int size;

  factory FileInfo.fromJson(Json j) => FileInfo(
    id: _int(j['id']),
    purpose: _enum(FilePurpose.values, j['purpose'], FilePurpose.proof),
    originalName: '${j['originalName'] ?? ''}',
    mime: '${j['mime'] ?? ''}',
    size: _int(j['size']),
  );
}

class DownloadUrl {
  const DownloadUrl({required this.url, this.expiresAt});

  final String url;
  final DateTime? expiresAt;

  factory DownloadUrl.fromJson(Json j) => DownloadUrl(url: '${j['url']}', expiresAt: _dt(j['expiresAt']));
}

class Company {
  const Company({required this.id, required this.name, this.approved = true, this.industry});

  final int id;
  final String name;

  /// False while our team hasn't checked a company someone added.
  final bool approved;

  /// The company's usual industry (set by our team or by earlier posts).
  final Label? industry;

  factory Company.fromJson(Json j) =>
      Company(id: _int(j['id']), name: '${j['name'] ?? ''}', approved: j['approved'] != false, industry: Label.fromJson(j['industry']));
}

// ---------------------------------------------------------------- job categories, skills

/// A code with its display name, e.g. ("civil-engineering", "Civil Engineering").
class Label {
  const Label(this.code, this.name, [this.serverName]);

  final String code, name;

  /// The server's English name when [name] is translated, so a search finds both.
  final String? serverName;

  static Label? fromJson(Object? j) => j is Map ? Label('${j['code'] ?? ''}', '${j['name'] ?? j['code'] ?? ''}') : null;
}

/// A field of work with its specializations (Engineering › Civil Engineering).
class JobField {
  const JobField({required this.code, required this.name, this.serverName, this.specializations = const []});

  final String code, name;

  /// See [Label.serverName].
  final String? serverName;
  final List<Label> specializations;

  factory JobField.fromJson(Json j) => JobField(
    code: '${j['code'] ?? ''}',
    name: '${j['name'] ?? ''}',
    specializations: [for (final s in (j['specializations'] as List? ?? const [])) ?Label.fromJson(s)],
  );
}

/// Job categories for every profession (GET /taxonomy).
class Taxonomy {
  const Taxonomy({this.fields = const [], this.industries = const [], this.seniorities = const []});

  final List<JobField> fields;
  final List<Label> industries;
  final List<String> seniorities;

  factory Taxonomy.fromJson(Json j) => Taxonomy(
    fields: _list(j['fields'], JobField.fromJson),
    industries: [for (final s in (j['industries'] as List? ?? const [])) ?Label.fromJson(s)],
    seniorities: [for (final s in (j['seniorities'] as List? ?? const [])) '$s'],
  );

  JobField? field(String? code) => code == null ? null : fields.where((f) => f.code == code).firstOrNull;

  /// The field a specialization belongs to.
  JobField? fieldOf(String? specialization) =>
      specialization == null ? null : fields.where((f) => f.specializations.any((s) => s.code == specialization)).firstOrNull;

  String? specializationName(String? code) {
    for (final f in fields) {
      for (final s in f.specializations) {
        if (s.code == code) return s.name;
      }
    }
    return null;
  }

  String? industryName(String? code) => industries.where((i) => i.code == code).firstOrNull?.name;
}

class SkillSuggestion {
  const SkillSuggestion({required this.name, this.type, this.pending = false, this.matchedAlias});

  final String name;

  /// SKILL, TOOL or CERTIFICATION.
  final String? type;

  /// Added by someone and waiting for review.
  final bool pending;

  /// The spelling that matched when it is not the name, e.g. "springboot".
  final String? matchedAlias;

  factory SkillSuggestion.fromJson(Json j) => SkillSuggestion(
    name: '${j['name'] ?? ''}',
    type: _str(j['type']),
    pending: j['status'] == 'PENDING',
    matchedAlias: _str(j['matchedAlias']),
  );
}

/// Before adding a skill that wasn't picked: the same skill under another spelling, close spellings, or a job title.
class SkillCheck {
  const SkillCheck({this.match, this.didYouMean = const [], this.looksLikeTitle = false, this.titleHint});

  final SkillSuggestion? match;
  final List<SkillSuggestion> didYouMean;
  final bool looksLikeTitle;
  final SkillSuggestion? titleHint;

  factory SkillCheck.fromJson(Json j) => SkillCheck(
    match: j['match'] == null ? null : SkillSuggestion.fromJson(j['match'] as Json),
    didYouMean: _list(j['didYouMean'], SkillSuggestion.fromJson),
    looksLikeTitle: j['looksLikeTitle'] == true,
    titleHint: j['titleHint'] == null ? null : SkillSuggestion.fromJson(j['titleHint'] as Json),
  );
}

class Verification {
  const Verification({
    required this.id,
    required this.status,
    this.otp,
    required this.platformLinkedinUrl,
    this.linkedinUrl,
    this.companyName,
    this.roleTitle,
    this.expiresAt,
    required this.expired,
    this.reason,
    this.createdAt,
  });

  final int id;
  final VerificationCodeStatus status;

  /// Only while PENDING.
  final String? otp;
  final String platformLinkedinUrl;
  final String? linkedinUrl, companyName, roleTitle, reason;
  final DateTime? expiresAt, createdAt;
  final bool expired;

  factory Verification.fromJson(Json j) => Verification(
    id: _int(j['id']),
    status: _enum(VerificationCodeStatus.values, j['status'], VerificationCodeStatus.pending),
    otp: _str(j['otp']),
    platformLinkedinUrl: '${j['platformLinkedinUrl'] ?? ''}',
    linkedinUrl: _str(j['linkedinUrl']),
    companyName: _str(j['companyName']),
    roleTitle: _str(j['roleTitle']),
    expiresAt: _dt(j['expiresAt']),
    expired: j['expired'] == true,
    reason: _str(j['reason']),
    createdAt: _dt(j['createdAt']),
  );
}

// ---------------------------------------------------------------- opportunities & offers

enum EmploymentType { fullTime, partTime, contract, internship }

enum WorkMode { onsite, hybrid, remote }

/// TOTAL: stop after `capacity` candidates accepted. AT_A_TIME: at most `capacity` in progress; each one marked
/// referred frees a spot.
enum CapacityMode { total, atATime }

extension CapacityModeWire on CapacityMode {
  String get apiName => this == CapacityMode.atATime ? 'AT_A_TIME' : 'TOTAL';
  static CapacityMode parse(Object? v) => v == 'AT_A_TIME' ? CapacityMode.atATime : CapacityMode.total;
}

/// A calendar date as the API sends it ("2026-12-31").
String apiDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class CreateOpportunity {
  const CreateOpportunity({
    required this.title,
    this.jobLink,
    this.internal = false,
    required this.specialization,
    this.industry,
    this.skills = const [],
    this.seniority,
    this.employmentType,
    this.workMode,
    this.applicationDeadline,
    this.location,
    this.description,
    this.price,
    required this.capacity,
    this.capacityMode = CapacityMode.total,
  });

  final String title;

  /// Profession: a specialization code from GET /taxonomy, e.g. "civil-engineering".
  final String specialization;

  /// The employer's industry code; the server defaults it to the company's.
  final String? industry;

  /// Up to 15, any spelling of a listed skill; others are added as new skills waiting for review.
  final List<String> skills;

  /// [jobLink] is required unless [internal].
  final String? jobLink, seniority, location, description;

  /// Not publicly advertised: referral only, the job link becomes optional.
  final bool internal;
  final EmploymentType? employmentType;
  final WorkMode? workMode;

  /// Last day to request (Cairo); not in the past.
  final DateTime? applicationDeadline;
  final num? price;
  final int capacity;
  final CapacityMode capacityMode;

  Json toJson() => _compact({
    'title': title,
    'jobLink': jobLink,
    'internal': internal,
    'specialization': specialization,
    'industry': industry,
    if (skills.isNotEmpty) 'skills': skills,
    'capacityMode': capacityMode.apiName,
    'seniority': seniority,
    'employmentType': employmentType?.wire,
    'workMode': workMode?.wire,
    'applicationDeadline': applicationDeadline == null ? null : apiDate(applicationDeadline!),
    'location': location,
    'description': description,
    'price': price,
    'capacity': capacity,
  });
}

class Opportunity {
  const Opportunity({
    required this.id,
    required this.companyId,
    required this.companyName,
    required this.title,
    this.jobLink,
    this.internal = false,
    this.field,
    this.specialization,
    this.industry,
    this.skills = const [],
    this.seniority,
    this.employmentType,
    this.workMode,
    this.applicationDeadline,
    this.deadlinePassed = false,
    this.location,
    this.description,
    required this.status,
    required this.openOffers,
    this.createdAt,
  });

  final int id, companyId, openOffers;
  final String companyName, title;

  /// Profession: field › specialization (Engineering › Civil Engineering), and the employer's industry.
  final Label? field, specialization, industry;
  final List<String> skills;
  final String? jobLink, seniority, location, description;
  final bool internal;
  final EmploymentType? employmentType;
  final WorkMode? workMode;
  final DateTime? applicationDeadline;

  /// New requests are refused (DEADLINE_PASSED).
  final bool deadlinePassed;
  final OpportunityStatus status;
  final DateTime? createdAt;

  factory Opportunity.fromJson(Json j) => Opportunity(
    id: _int(j['id']),
    companyId: _int(j['companyId']),
    companyName: '${j['companyName'] ?? ''}',
    title: '${j['title'] ?? ''}',
    jobLink: _str(j['jobLink']),
    internal: j['internal'] == true,
    field: Label.fromJson(j['field']),
    specialization: Label.fromJson(j['specialization']),
    industry: Label.fromJson(j['industry']),
    skills: [for (final s in (j['skills'] as List? ?? const [])) '$s'],
    seniority: _str(j['seniority']),
    employmentType: _enumN(EmploymentType.values, j['employmentType']),
    workMode: _enumN(WorkMode.values, j['workMode']),
    applicationDeadline: _dt(j['applicationDeadline']),
    deadlinePassed: j['deadlinePassed'] == true,
    location: _str(j['location']),
    description: _str(j['description']),
    status: _enum(OpportunityStatus.values, j['status'], OpportunityStatus.open),
    openOffers: _int(j['openOffers']),
    createdAt: _dt(j['createdAt']),
  );
}

class Page<T> {
  const Page({required this.content, required this.totalElements, required this.totalPages, required this.number, required this.size});

  final List<T> content;
  final int totalElements, totalPages, number, size;

  bool get isLast => number + 1 >= totalPages;

  factory Page.fromJson(Json j, T Function(Json) item) => Page(
    content: _list(j['content'], item),
    totalElements: _int(j['totalElements']),
    totalPages: _int(j['totalPages']),
    number: _int(j['number']),
    size: _int(j['size']),
  );
}

class OfferCard {
  const OfferCard({
    required this.offerId,
    required this.price,
    required this.capacity,
    required this.remainingCapacity,
    required this.status,
    required this.referrer,
    this.capacityMode = CapacityMode.total,
  });

  final int offerId, capacity;

  /// Spots open now (AT_A_TIME: until one in progress is referred).
  final int remainingCapacity;
  final double price;
  final OfferStatus status;
  final CapacityMode capacityMode;
  final PublicReferrer referrer;

  factory OfferCard.fromJson(Json j) => OfferCard(
    offerId: _int(j['offerId']),
    price: _num(j['price']),
    capacity: _int(j['capacity']),
    remainingCapacity: _int(j['remainingCapacity']),
    status: _enum(OfferStatus.values, j['status'], OfferStatus.open),
    capacityMode: CapacityModeWire.parse(j['capacityMode']),
    referrer: PublicReferrer.fromJson(j['referrer'] as Json?),
  );
}

class MyOffer {
  const MyOffer({
    required this.offerId,
    required this.opportunity,
    required this.price,
    required this.capacity,
    required this.acceptedCount,
    required this.status,
    this.othersReferring = 0,
    this.capacityMode = CapacityMode.total,
    this.createdAt,
  });

  final int offerId, capacity, acceptedCount;

  /// Colleagues also taking requests on this post.
  final int othersReferring;
  final Opportunity opportunity;
  final double price;
  final OfferStatus status;
  final CapacityMode capacityMode;
  final DateTime? createdAt;

  factory MyOffer.fromJson(Json j) => MyOffer(
    offerId: _int(j['offerId']),
    opportunity: Opportunity.fromJson(j['opportunity'] as Json),
    price: _num(j['price']),
    capacity: _int(j['capacity']),
    acceptedCount: _int(j['acceptedCount']),
    status: _enum(OfferStatus.values, j['status'], OfferStatus.open),
    othersReferring: _int(j['othersReferring']),
    capacityMode: CapacityModeWire.parse(j['capacityMode']),
    createdAt: _dt(j['createdAt']),
  );
}

class ClearResult {
  const ClearResult({required this.offerId, required this.closedRequests, this.postRemoved = false, this.othersReferring = 0});

  final int offerId, closedRequests, othersReferring;
  final bool postRemoved;

  factory ClearResult.fromJson(Json j) => ClearResult(
    offerId: _int(j['offerId']),
    closedRequests: _int(j['closedRequests']),
    postRemoved: j['postRemoved'] == true,
    othersReferring: _int(j['othersReferring']),
  );
}

/// After withdrawing an offer or deleting a post: the post stays while colleagues still refer on it.
class WithdrawResult {
  const WithdrawResult({this.postRemoved = true, this.othersReferring = 0, this.handedOver = false});

  final bool postRemoved;
  final int othersReferring;

  /// The creator left; the post now belongs to the colleague who joined first.
  final bool handedOver;

  factory WithdrawResult.fromJson(Object? d) {
    if (d is! Map) return const WithdrawResult();
    return WithdrawResult(
      postRemoved: d['postRemoved'] != false,
      othersReferring: _int(d['othersReferring']),
      handedOver: d['handedOver'] == true,
    );
  }
}

// ---------------------------------------------------------------- requests

class CreateRequest {
  const CreateRequest({required this.offerId, this.cvId, this.linkedinUrl, this.message});

  final int offerId;

  /// Which saved CV link to send (may be left out when there is exactly one).
  final int? cvId;
  final String? linkedinUrl, message;

  Json toJson() => _compact({'offerId': offerId, 'cvId': cvId, 'linkedinUrl': linkedinUrl, 'message': message});
}

class OpportunitySummary {
  const OpportunitySummary({
    required this.id,
    required this.title,
    required this.companyName,
    this.specialization,
    this.seniority,
    this.location,
    this.jobLink,
  });

  final int id;
  final String title, companyName;

  /// The profession's name, e.g. "Civil Engineering".
  final String? specialization;
  final String? seniority, location, jobLink;

  factory OpportunitySummary.fromJson(Json? j) => OpportunitySummary(
    id: _int(j?['id']),
    title: '${j?['title'] ?? ''}',
    companyName: '${j?['companyName'] ?? ''}',
    specialization: _str(j?['specialization']),
    seniority: _str(j?['seniority']),
    location: _str(j?['location']),
    jobLink: _str(j?['jobLink']),
  );
}

/// Only present for the referrer (and admins).
class CandidateSummary {
  const CandidateSummary({required this.fullName, this.photoFileId, this.linkedinUrl, this.cvLabel, this.cvUrl});

  final String fullName;
  final int? photoFileId;
  final String? linkedinUrl;

  /// The CV link as sent with the request, and its name.
  final String? cvLabel, cvUrl;

  factory CandidateSummary.fromJson(Json j) => CandidateSummary(
    fullName: '${j['fullName'] ?? ''}',
    photoFileId: _intN(j['photoFileId']),
    linkedinUrl: _str(j['linkedinUrl']),
    cvLabel: _str(j['cvLabel']),
    cvUrl: _str(j['cvUrl']),
  );
}

class RequestView {
  const RequestView({
    required this.id,
    required this.status,
    required this.disputed,
    required this.opportunity,
    required this.offerId,
    required this.price,
    this.payoutMode,
    this.message,
    this.rejectionReason,
    this.rejectionFeedback,
    this.expiresAt,
    this.awaitingInterviewConfirm = false,
    this.createdAt,
    this.updatedAt,
    required this.referrer,
    this.candidate,
    this.viewerSide,
    this.chatStartedAt,
    this.chatOpenUntil,
    this.askToExtend = false,
    this.statusCheck = false,
    this.statusCheckLocksAt,
  });

  final int id, offerId;
  final RequestStatus status;
  final bool disputed;
  final OpportunitySummary opportunity;
  final double price;
  final PayoutMode? payoutMode;
  final String? message;
  final RejectionReason? rejectionReason;

  /// The referrer's written feedback on a rejection.
  final String? rejectionFeedback;
  final DateTime? expiresAt, createdAt, updatedAt;

  /// The referrer reported an interview and the job seeker hasn't answered yet (no deadline; points on hold).
  final bool awaitingInterviewConfirm;
  final PublicReferrer referrer;
  final CandidateSummary? candidate;

  /// Which side the signed-in user is on for this request ('CANDIDATE' or 'REFERRER'); one account can be both.
  final String? viewerSide;

  /// When the referrer sent the first chat message. The job seeker can write only from then on.
  final DateTime? chatStartedAt;

  /// A completed request's chat stays open until then (to prepare for the interview); null: it follows the status.
  final DateTime? chatOpenUntil;

  /// For the referrer: ask now "Still planning to refer?" / "Any news from HR?" (more time). Not a status.
  final bool askToExtend;

  /// For the job seeker: "Any news from the company?" is waiting for their answer.
  final bool statusCheck;

  /// When that unanswered question stops new requests (paid referrals; null: never).
  final DateTime? statusCheckLocksAt;

  /// The signed-in user received this request (they review it), rather than sent it.
  bool get viewedAsReferrer => viewerSide == 'REFERRER';

  /// The referrer has written in the chat, so the job seeker can reply.
  bool get chatStarted => chatStartedAt != null;

  factory RequestView.fromJson(Json j) => RequestView(
    id: _int(j['id']),
    status: _enum(RequestStatus.values, j['status'], RequestStatus.unknown),
    disputed: j['disputed'] == true,
    opportunity: OpportunitySummary.fromJson(j['opportunity'] as Json?),
    offerId: _int(j['offerId']),
    price: _num(j['price']),
    payoutMode: _enumN(PayoutMode.values, j['payoutMode']),
    message: _str(j['message']),
    rejectionReason: _enumN(RejectionReason.values, j['rejectionReason']),
    rejectionFeedback: _str(j['rejectionFeedback']),
    expiresAt: _dt(j['expiresAt']),
    awaitingInterviewConfirm: j['awaitingInterviewConfirm'] == true,
    createdAt: _dt(j['createdAt']),
    updatedAt: _dt(j['updatedAt']),
    referrer: PublicReferrer.fromJson(j['referrer'] as Json?),
    candidate: j['candidate'] == null ? null : CandidateSummary.fromJson(j['candidate'] as Json),
    viewerSide: _str(j['viewerSide']),
    chatStartedAt: _dt(j['chatStartedAt']),
    chatOpenUntil: _dt(j['chatOpenUntil']),
    askToExtend: j['askToExtend'] == true,
    statusCheck: j['statusCheck'] == true,
    statusCheckLocksAt: _dt(j['statusCheckLocksAt']),
  );
}

class HistoryEntry {
  const HistoryEntry({this.fromStatus, required this.toStatus, required this.actorType, this.reasonCode, this.reasonText, this.createdAt});

  final RequestStatus? fromStatus;
  final RequestStatus toStatus;
  final ActorType actorType;
  final String? reasonCode, reasonText;
  final DateTime? createdAt;

  factory HistoryEntry.fromJson(Json j) => HistoryEntry(
    fromStatus: _enumN(RequestStatus.values, j['fromStatus']),
    toStatus: _enum(RequestStatus.values, j['toStatus'], RequestStatus.unknown),
    actorType: _enum(ActorType.values, j['actorType'], ActorType.system),
    reasonCode: _str(j['reasonCode']),
    reasonText: _str(j['reasonText']),
    createdAt: _dt(j['createdAt']),
  );
}

// ---------------------------------------------------------------- notifications

class AppNotification {
  const AppNotification({required this.id, required this.type, required this.payload, this.readAt, required this.createdAt});

  final int id;

  /// e.g. NEW_REQUEST. Kept as the wire string so new types still render (as `notif.default`).
  final String type;
  final Json payload;
  final DateTime? readAt;
  final DateTime createdAt;

  bool get read => readAt != null;

  /// App path for deep links, e.g. /requests/42.
  String? get link => _str(payload['link']);

  /// The job and company a request alert is about (older alerts get them from the server too), if any.
  String? get jobTitle => _str(payload['opportunityTitle']);
  String? get company => _str(payload['company']);
  int? get requestId => payload['requestId'] == null ? null : int.tryParse('${payload['requestId']}');

  /// The new status, for a request status change.
  RequestStatus? get toStatus => type == 'REQUEST_STATUS_CHANGED' ? _enumN(RequestStatus.values, payload['to']) : null;

  factory AppNotification.fromJson(Json j) => AppNotification(
    id: _int(j['id']),
    type: '${j['type'] ?? ''}',
    payload: _decodePayload(j['payloadJson']),
    readAt: _dt(j['readAt']),
    createdAt: _dtReq(j['createdAt']),
  );
}

Json _decodePayload(Object? raw) {
  if (raw is Map) return raw.cast<String, dynamic>();
  if (raw is! String || raw.isEmpty) return const {};
  try {
    final v = jsonDecode(raw);
    return v is Map ? v.cast<String, dynamic>() : const {};
  } on FormatException {
    return const {};
  }
}

// ---------------------------------------------------------------- chat, proofs

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.requestId,
    required this.senderRole,
    required this.mine,
    this.body,
    this.attachmentFileId,
    required this.createdAt,
    this.editedAt,
    this.deleted = false,
    this.seen = false,
  });

  final int id, requestId;

  /// The sender is a role, never a user id.
  final ActorType senderRole;
  final bool mine;
  final String? body;
  final int? attachmentFileId;
  final DateTime createdAt;
  final DateTime? editedAt;
  final bool deleted;

  /// Your own message has been read by the other party.
  final bool seen;

  ChatMessage withSeen() => ChatMessage(
    id: id,
    requestId: requestId,
    senderRole: senderRole,
    mine: mine,
    body: body,
    attachmentFileId: attachmentFileId,
    createdAt: createdAt,
    editedAt: editedAt,
    deleted: deleted,
    seen: true,
  );

  factory ChatMessage.fromJson(Json j) => ChatMessage(
    id: _int(j['id']),
    requestId: _int(j['requestId']),
    senderRole: _enum(ActorType.values, j['senderRole'], ActorType.system),
    mine: j['mine'] == true,
    body: _str(j['body']),
    attachmentFileId: _intN(j['attachmentFileId']),
    createdAt: _dtReq(j['createdAt']),
    editedAt: _dt(j['editedAt']),
    deleted: j['deleted'] == true,
    seen: j['seen'] == true,
  );
}

/// One row of the chat inbox.
class ChatSummary {
  const ChatSummary({required this.request, this.lastMessage, required this.unread, required this.writable, required this.side});

  final RequestView request;
  final ChatMessage? lastMessage;
  final int unread;
  final bool writable;

  /// Which side of the request I am on (CANDIDATE or REFERRER).
  final ActorType side;

  factory ChatSummary.fromJson(Json j) => ChatSummary(
    request: RequestView.fromJson(j['request'] as Json),
    lastMessage: j['lastMessage'] == null ? null : ChatMessage.fromJson(j['lastMessage'] as Json),
    unread: _int(j['unread']),
    writable: j['writable'] == true,
    side: _enum(ActorType.values, j['side'], ActorType.candidate),
  );
}

/// The other party read my messages up to [lastReadId].
class ReadReceipt {
  const ReadReceipt(this.requestId, this.lastReadId);

  final int requestId, lastReadId;

  factory ReadReceipt.fromJson(Json j) => ReadReceipt(_int(j['requestId']), _int(j['lastReadId']));
}

/// The other party is typing.
class TypingSignal {
  const TypingSignal(this.requestId, this.role);

  final int requestId;
  final ActorType role;

  factory TypingSignal.fromJson(Json j) => TypingSignal(_int(j['requestId']), _enum(ActorType.values, j['role'], ActorType.system));
}

class Proof {
  const Proof({
    required this.id,
    required this.type,
    required this.uploadedByRole,
    required this.mine,
    required this.fileId,
    this.createdAt,
  });

  final int id, fileId;
  final ProofType type;
  final ActorType uploadedByRole;
  final bool mine;
  final DateTime? createdAt;

  factory Proof.fromJson(Json j) => Proof(
    id: _int(j['id']),
    type: _enum(ProofType.values, j['type'], ProofType.referral),
    uploadedByRole: _enum(ActorType.values, j['uploadedByRole'], ActorType.system),
    mine: j['mine'] == true,
    fileId: _int(j['fileId']),
    createdAt: _dt(j['createdAt']),
  );
}

// ---------------------------------------------------------------- payments

class PaymentInstructions {
  const PaymentInstructions({required this.method, this.payTo, this.payToName, this.checkoutUrl, this.payLink});

  final String method;

  /// The referrer's (Direct) or the platform's InstaPay number. Shown only in the candidate's payment step.
  final String? payTo;

  /// The name InstaPay shows for that account ("AHMED R**** J****"); check it before sending.
  final String? payToName;
  final String? checkoutUrl;

  /// InstaPay's pay link for that account (https://ipn.eg/...), when there is one.
  final String? payLink;

  factory PaymentInstructions.fromJson(Json j) => PaymentInstructions(
    method: '${j['method'] ?? ''}',
    payTo: _str(j['payTo']),
    payToName: _str(j['payToName']),
    checkoutUrl: _str(j['checkoutUrl']),
    payLink: _str(j['payLink']),
  );
}

class Payment {
  const Payment({
    required this.id,
    required this.requestId,
    required this.mode,
    required this.status,
    required this.amount,
    this.commissionPct,
    this.commissionAmount,
    this.referrerNet,
    this.instructions,
    this.payoutReference,
    this.dueAt,
    this.paidMarkedAt,
    this.confirmedAt,
    this.payoutAt,
  });

  final int id, requestId;
  final PayoutMode mode;
  final PaymentStatus status;
  final double amount;
  final double? commissionPct, commissionAmount, referrerNet;
  final PaymentInstructions? instructions;
  final String? payoutReference;
  final DateTime? dueAt, paidMarkedAt, confirmedAt, payoutAt;

  factory Payment.fromJson(Json j) => Payment(
    id: _int(j['id']),
    requestId: _int(j['requestId']),
    mode: _enum(PayoutMode.values, j['mode'], PayoutMode.direct),
    status: _enum(PaymentStatus.values, j['status'], PaymentStatus.due),
    amount: _num(j['amount']),
    commissionPct: _numN(j['commissionPct']),
    commissionAmount: _numN(j['commissionAmount']),
    referrerNet: _numN(j['referrerNet']),
    instructions: j['instructions'] == null ? null : PaymentInstructions.fromJson(j['instructions'] as Json),
    payoutReference: _str(j['payoutReference']),
    dueAt: _dt(j['dueAt']),
    paidMarkedAt: _dt(j['paidMarkedAt']),
    confirmedAt: _dt(j['confirmedAt']),
    payoutAt: _dt(j['payoutAt']),
  );
}

class Commission {
  const Commission({
    required this.id,
    required this.paymentId,
    required this.requestId,
    required this.amount,
    required this.status,
    this.dueAt,
    required this.overdue,
    this.proofFileId,
    this.createdAt,
    this.rejectReason,
    this.instructions,
  });

  final int id, paymentId, requestId;

  /// Our InstaPay, while it is still to pay.
  final PaymentInstructions? instructions;

  /// Why the admin rejected the last proof (only while [CommissionStatus.proofRejected]).
  final String? rejectReason;

  /// Posting and joining jobs wait for this one: no proof yet, or the proof was rejected.
  bool get blocksPosting => status == CommissionStatus.pending || status == CommissionStatus.proofRejected;
  final double amount;
  final CommissionStatus status;
  final DateTime? dueAt, createdAt;

  /// An overdue PENDING commission blocks accepting new requests.
  final bool overdue;
  final int? proofFileId;

  factory Commission.fromJson(Json j) => Commission(
    id: _int(j['id']),
    paymentId: _int(j['paymentId']),
    requestId: _int(j['requestId']),
    amount: _num(j['amount']),
    status: _enum(CommissionStatus.values, j['status'], CommissionStatus.pending),
    dueAt: _dt(j['dueAt']),
    overdue: j['overdue'] == true,
    proofFileId: _intN(j['proofFileId']),
    createdAt: _dt(j['createdAt']),
    rejectReason: _str(j['rejectReason']),
    instructions: j['instructions'] == null ? null : PaymentInstructions.fromJson(j['instructions'] as Json),
  );
}

// ---------------------------------------------------------------- reports

class Report {
  const Report({
    required this.id,
    required this.requestId,
    required this.reporterRole,
    required this.reason,
    this.description,
    required this.status,
    this.resolution,
    this.attachmentFileIds = const [],
    this.createdAt,
    this.resolvedAt,
  });

  final int id, requestId;
  final ActorType reporterRole;
  final ReportReason reason;
  final String? description, resolution;
  final ReportStatus status;
  final List<int> attachmentFileIds;
  final DateTime? createdAt, resolvedAt;

  factory Report.fromJson(Json j) => Report(
    id: _int(j['id']),
    requestId: _int(j['requestId']),
    reporterRole: _enum(ActorType.values, j['reporterRole'], ActorType.system),
    reason: _enum(ReportReason.values, j['reason'], ReportReason.other),
    description: _str(j['description']),
    status: _enum(ReportStatus.values, j['status'], ReportStatus.open),
    resolution: _str(j['resolution']),
    attachmentFileIds: [for (final v in (j['attachmentFileIds'] as List? ?? const [])) _int(v)],
    createdAt: _dt(j['createdAt']),
    resolvedAt: _dt(j['resolvedAt']),
  );
}

/// How a skill relates to others, for "Includes …" and "Also try" under a skill search.
class SkillGraph {
  const SkillGraph({this.broader = const [], this.narrower = const [], this.related = const []});

  final List<String> broader, narrower, related;

  static List<String> _names(Object? v) => [for (final x in (v as List? ?? const [])) if (x is Map) '${x['name'] ?? ''}'];

  factory SkillGraph.fromJson(Json j) =>
      SkillGraph(broader: _names(j['broader']), narrower: _names(j['narrower']), related: _names(j['related']));
}
