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

enum FilePurpose { cv, photo, proof, chatAttachment, reportAttachment }

enum OfferStatus { open, full, cleared, deleted }

enum OpportunityStatus { open, closed, deleted }

enum VerificationCodeStatus { pending, approved, rejected, superseded }

enum ProofType { referral, interview, payment, commission }

enum PaymentStatus { due, markedPaid, confirmed, payoutSent }

enum CommissionStatus { pending, proofUploaded, confirmed }

enum ReportReason { didNotPay, didNotRefer, fakeProfile, abuse, other, interviewDispute }

enum ReportStatus { open, dismissed, actionTaken }

enum DevicePlatform { android, ios }

// ---------------------------------------------------------------- auth

class Me {
  const Me({
    required this.id,
    required this.role,
    this.roles = const [],
    required this.username,
    this.email,
    this.linkedinUrl,
  });

  final int id;

  /// The role this session acts as.
  final Role role;

  /// Every role the account holds (an account can be both job seeker and referrer).
  final List<Role> roles;

  /// Sign-in name (lowercase).
  final String username;

  /// Only Google accounts have one.
  final String? email;
  final String? linkedinUrl;

  /// Whether the account holds [r] (older stored users only know their one role).
  bool holds(Role r) => (roles.isEmpty ? [role] : roles).contains(r);

  factory Me.fromJson(Json j) => Me(
    id: _int(j['id']),
    role: _enum(Role.values, j['role'], Role.candidate),
    roles: [for (final r in (j['roles'] as List? ?? const [])) ?_enumN(Role.values, r)],
    username: '${j['username'] ?? ''}',
    email: _str(j['email']),
    linkedinUrl: _str(j['linkedinUrl']),
  );

  Json toJson() => _compact({
    'id': id,
    'role': role.wire,
    'roles': [for (final r in roles) r.wire],
    'username': username,
    'email': email,
    'linkedinUrl': linkedinUrl,
  });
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

class RegisterRequest {
  const RegisterRequest({
    required this.username,
    required this.password,
    required this.role,
    required this.fullName,
    required this.linkedinUrl,
    this.bothRoles = false,
  });

  final String username, password, fullName, linkedinUrl;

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

/// The details that finish a Google sign-up. A referrer can add where they work (the company code starts right
/// away) and appear [anonymous] under a [nickname] they pick. Referrers can always look for a job too.
class GoogleSignUp {
  const GoogleSignUp({
    required this.role,
    required this.fullName,
    required this.linkedinUrl,
    this.companyName,
    this.roleTitle,
    this.anonymous = false,
    this.nickname,
  });

  final Role role;
  final String fullName, linkedinUrl;
  final String? companyName, roleTitle, nickname;
  final bool anonymous;

  Json toJson() => _compact({
    'role': role.wire,
    'fullName': fullName,
    'linkedinUrl': linkedinUrl,
    'companyName': companyName,
    'roleTitle': roleTitle,
    if (role == Role.referrer) 'anonymous': anonymous,
    'nickname': anonymous ? nickname : null,
  });
}

// ---------------------------------------------------------------- profiles

class CandidateProfile {
  const CandidateProfile({required this.userId, required this.fullName, this.cvs = const [], required this.pointsBalance});

  final int userId;
  final String fullName;

  /// Links to the job seeker's CVs (up to [Cv.max]); one is picked for each request.
  final List<Cv> cvs;
  final int pointsBalance;

  factory CandidateProfile.fromJson(Json j) => CandidateProfile(
    userId: _int(j['userId']),
    fullName: '${j['fullName'] ?? ''}',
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

  factory Cv.fromJson(Json j) => Cv(id: _int(j['id']), label: '${j['label'] ?? ''}', url: '${j['url'] ?? ''}', createdAt: _dt(j['createdAt']));
}

class Interest {
  const Interest({this.roleCategory, this.companyId, this.seniority, this.location});

  final String? roleCategory;
  final int? companyId;
  final String? seniority;
  final String? location;

  factory Interest.fromJson(Json j) => Interest(
    roleCategory: _str(j['roleCategory']),
    companyId: _intN(j['companyId']),
    seniority: _str(j['seniority']),
    location: _str(j['location']),
  );

  Json toJson() => _compact({'roleCategory': roleCategory, 'companyId': companyId, 'seniority': seniority, 'location': location});
}

class PointsBalance {
  const PointsBalance({required this.balance, required this.dailyAllowance, this.nextResetAt});

  final int balance;
  final int dailyAllowance;
  final DateTime? nextResetAt;

  factory PointsBalance.fromJson(Json j) =>
      PointsBalance(balance: _int(j['balance']), dailyAllowance: _int(j['dailyAllowance']), nextResetAt: _dt(j['nextResetAt']));
}

class ReferrerStats {
  const ReferrerStats({
    this.requestsAccepted = 0,
    this.referralsSent = 0,
    this.reachedInterview = 0,
    this.interviewRate,
    this.averageRating,
    this.ratingCount = 0,
    this.expiredWithoutAction = 0,
    this.avgResponseMinutes,
  });

  final int requestsAccepted, referralsSent, reachedInterview, ratingCount, expiredWithoutAction;
  final double? interviewRate, averageRating;
  final int? avgResponseMinutes;

  factory ReferrerStats.fromJson(Json? j) => j == null
      ? const ReferrerStats()
      : ReferrerStats(
          requestsAccepted: _int(j['requestsAccepted']),
          referralsSent: _int(j['referralsSent']),
          reachedInterview: _int(j['reachedInterview']),
          interviewRate: _numN(j['interviewRate']),
          averageRating: _numN(j['averageRating']),
          ratingCount: _int(j['ratingCount']),
          expiredWithoutAction: _int(j['expiredWithoutAction']),
          avgResponseMinutes: _intN(j['avgResponseMinutes']),
        );
}

class Review {
  const Review({required this.stars, this.comment, this.createdAt});

  final int stars;
  final String? comment;
  final DateTime? createdAt;

  factory Review.fromJson(Json j) => Review(stars: _int(j['stars']), comment: _str(j['comment']), createdAt: _dt(j['createdAt']));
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
    this.recentReviews = const [],
  });

  final String displayName;
  final bool anonymous;
  final String? companyName, roleTitle, linkedinUrl;
  final int? photoFileId;
  final bool verifiedProfile, verifiedEmployee;
  final ReferrerStats stats;
  final List<Review> recentReviews;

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
      recentReviews: _list(j['recentReviews'], Review.fromJson),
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
    this.stats = const ReferrerStats(),
  });

  final int userId;
  final String fullName;
  final int? photoFileId, companyId;
  final String? companyName, roleTitle, instapayNumber;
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
    stats: ReferrerStats.fromJson(j['stats'] as Json?),
  );
}

class UpdateReferrerProfile {
  const UpdateReferrerProfile({this.fullName, this.photoFileId, this.displayMode, this.payoutMode, this.instapayNumber});

  final String? fullName, instapayNumber;
  final int? photoFileId;
  final DisplayMode? displayMode;
  final PayoutMode? payoutMode;

  Json toJson() => _compact({
    'fullName': fullName,
    'photoFileId': photoFileId,
    'displayMode': displayMode?.wire,
    'payoutMode': payoutMode?.wire,
    'instapayNumber': instapayNumber,
  });
}

class PayoutPreview {
  const PayoutPreview({
    required this.price,
    required this.directCommissionPct,
    required this.directNet,
    required this.platformCommissionPct,
    required this.platformNet,
  });

  final double price, directCommissionPct, directNet, platformCommissionPct, platformNet;

  factory PayoutPreview.fromJson(Json j) => PayoutPreview(
    price: _num(j['price']),
    directCommissionPct: _num(j['directCommissionPct']),
    directNet: _num(j['directNet']),
    platformCommissionPct: _num(j['platformCommissionPct']),
    platformNet: _num(j['platformNet']),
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
  const Company({required this.id, required this.name});

  final int id;
  final String name;

  factory Company.fromJson(Json j) => Company(id: _int(j['id']), name: '${j['name'] ?? ''}');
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

/// A calendar date as the API sends it ("2026-12-31").
String apiDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class CreateOpportunity {
  const CreateOpportunity({
    required this.title,
    this.jobLink,
    this.jobExternalId,
    this.internal = false,
    required this.roleCategory,
    this.seniority,
    this.employmentType,
    this.workMode,
    this.applicationDeadline,
    this.location,
    this.description,
    this.price,
    required this.capacity,
  });

  final String title, roleCategory;

  /// [jobLink] is optional (always null for [internal] roles).
  final String? jobLink, jobExternalId, seniority, location, description;

  /// Not publicly advertised: referral only, no job link needed.
  final bool internal;
  final EmploymentType? employmentType;
  final WorkMode? workMode;

  /// Last day to request (Cairo); not in the past.
  final DateTime? applicationDeadline;
  final num? price;
  final int capacity;

  Json toJson() => _compact({
    'title': title,
    'jobLink': jobLink,
    'jobExternalId': jobExternalId,
    'internal': internal,
    'roleCategory': roleCategory,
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
    this.jobExternalId,
    this.internal = false,
    required this.roleCategory,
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
  final String companyName, title, roleCategory;
  final String? jobLink, jobExternalId, seniority, location, description;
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
    jobExternalId: _str(j['jobExternalId']),
    internal: j['internal'] == true,
    roleCategory: '${j['roleCategory'] ?? 'OTHER'}',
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
  });

  final int offerId, capacity, remainingCapacity;
  final double price;
  final OfferStatus status;
  final PublicReferrer referrer;

  factory OfferCard.fromJson(Json j) => OfferCard(
    offerId: _int(j['offerId']),
    price: _num(j['price']),
    capacity: _int(j['capacity']),
    remainingCapacity: _int(j['remainingCapacity']),
    status: _enum(OfferStatus.values, j['status'], OfferStatus.open),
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
    this.createdAt,
  });

  final int offerId, capacity, acceptedCount;
  final Opportunity opportunity;
  final double price;
  final OfferStatus status;
  final DateTime? createdAt;

  factory MyOffer.fromJson(Json j) => MyOffer(
    offerId: _int(j['offerId']),
    opportunity: Opportunity.fromJson(j['opportunity'] as Json),
    price: _num(j['price']),
    capacity: _int(j['capacity']),
    acceptedCount: _int(j['acceptedCount']),
    status: _enum(OfferStatus.values, j['status'], OfferStatus.open),
    createdAt: _dt(j['createdAt']),
  );
}

class ClearResult {
  const ClearResult({required this.offerId, required this.closedRequests});

  final int offerId, closedRequests;

  factory ClearResult.fromJson(Json j) => ClearResult(offerId: _int(j['offerId']), closedRequests: _int(j['closedRequests']));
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
    required this.roleCategory,
    this.seniority,
    this.location,
    this.jobLink,
  });

  final int id;
  final String title, companyName, roleCategory;
  final String? seniority, location, jobLink;

  factory OpportunitySummary.fromJson(Json? j) => OpportunitySummary(
    id: _int(j?['id']),
    title: '${j?['title'] ?? ''}',
    companyName: '${j?['companyName'] ?? ''}',
    roleCategory: '${j?['roleCategory'] ?? 'OTHER'}',
    seniority: _str(j?['seniority']),
    location: _str(j?['location']),
    jobLink: _str(j?['jobLink']),
  );
}

/// Only present for the referrer (and admins).
class CandidateSummary {
  const CandidateSummary({required this.fullName, this.linkedinUrl, this.cvLabel, this.cvUrl});

  final String fullName;
  final String? linkedinUrl;

  /// The CV link as sent with the request, and its name.
  final String? cvLabel, cvUrl;

  factory CandidateSummary.fromJson(Json j) => CandidateSummary(
    fullName: '${j['fullName'] ?? ''}',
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
    this.expiresAt,
    this.interviewConfirmDeadline,
    this.createdAt,
    this.updatedAt,
    required this.referrer,
    this.candidate,
    this.viewerSide,
  });

  final int id, offerId;
  final RequestStatus status;
  final bool disputed;
  final OpportunitySummary opportunity;
  final double price;
  final PayoutMode? payoutMode;
  final String? message;
  final RejectionReason? rejectionReason;
  final DateTime? expiresAt, interviewConfirmDeadline, createdAt, updatedAt;
  final PublicReferrer referrer;
  final CandidateSummary? candidate;

  /// Which side the signed-in user is on for this request ('CANDIDATE' or 'REFERRER'); one account can be both.
  final String? viewerSide;

  /// The signed-in user received this request (they review it), rather than sent it.
  bool get viewedAsReferrer => viewerSide == 'REFERRER';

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
    expiresAt: _dt(j['expiresAt']),
    interviewConfirmDeadline: _dt(j['interviewConfirmDeadline']),
    createdAt: _dt(j['createdAt']),
    updatedAt: _dt(j['updatedAt']),
    referrer: PublicReferrer.fromJson(j['referrer'] as Json?),
    candidate: j['candidate'] == null ? null : CandidateSummary.fromJson(j['candidate'] as Json),
    viewerSide: _str(j['viewerSide']),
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
  });

  final int id, requestId;

  /// The sender is a role, never a user id.
  final ActorType senderRole;
  final bool mine;
  final String? body;
  final int? attachmentFileId;
  final DateTime createdAt;

  factory ChatMessage.fromJson(Json j) => ChatMessage(
    id: _int(j['id']),
    requestId: _int(j['requestId']),
    senderRole: _enum(ActorType.values, j['senderRole'], ActorType.system),
    mine: j['mine'] == true,
    body: _str(j['body']),
    attachmentFileId: _intN(j['attachmentFileId']),
    createdAt: _dtReq(j['createdAt']),
  );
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
  const PaymentInstructions({required this.method, this.payTo, this.checkoutUrl});

  final String method;

  /// The referrer's (Direct) or the platform's InstaPay number. Shown only in the candidate's payment step.
  final String? payTo;
  final String? checkoutUrl;

  factory PaymentInstructions.fromJson(Json j) =>
      PaymentInstructions(method: '${j['method'] ?? ''}', payTo: _str(j['payTo']), checkoutUrl: _str(j['checkoutUrl']));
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
  });

  final int id, paymentId, requestId;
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
  );
}

// ---------------------------------------------------------------- reports, ratings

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

class Rating {
  const Rating({required this.requestId, required this.stars, this.comment, this.createdAt});

  final int requestId, stars;
  final String? comment;
  final DateTime? createdAt;

  factory Rating.fromJson(Json j) =>
      Rating(requestId: _int(j['requestId']), stars: _int(j['stars']), comment: _str(j['comment']), createdAt: _dt(j['createdAt']));
}
