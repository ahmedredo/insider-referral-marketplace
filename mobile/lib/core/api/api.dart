import 'package:dio/dio.dart';

import 'api_error.dart';
import 'models.dart';

const _b = '/api/v1';

/// One method per operationId in /api/openapi.yaml (candidate + referrer side).
/// Every method throws [ApiError] on failure.
class Api {
  Api(this._dio);

  final Dio _dio;

  Future<T> _call<T>(Future<Response<dynamic>> request, T Function(dynamic data) parse) async {
    try {
      final r = await request;
      return parse(r.data);
    } on DioException catch (e) {
      throw ApiError.of(e);
    }
  }

  Future<void> _void(Future<Response<dynamic>> request) => _call(request, (_) {});

  static Json _j(dynamic d) => d as Json;
  static List<T> _l<T>(dynamic d, T Function(Json) f) => [for (final e in d as List) f(e as Json)];

  static Map<String, dynamic> _q(Map<String, Object?> m) => {
    for (final e in m.entries)
      if (e.value != null && e.value != '') e.key: e.value,
  };

  // ---- auth (X-Client: mobile is a default header, so tokens come back in the body)
  Future<TokenResponse> register(RegisterRequest body) =>
      _call(_dio.post('$_b/auth/register', data: body.toJson()), (d) => TokenResponse.fromJson(_j(d)));

  Future<TokenResponse> login(String username, String password) =>
      _call(_dio.post('$_b/auth/login', data: {'username': username, 'password': password}), (d) => TokenResponse.fromJson(_j(d)));
  Future<TokenResponse> refresh(String refreshToken) =>
      _call(_dio.post('$_b/auth/refresh', data: {'refreshToken': refreshToken}), (d) => TokenResponse.fromJson(_j(d)));

  /// Sign in (or finish a new sign-up) with a Google ID token. A new account gets GOOGLE_SIGNUP_REQUIRED until the
  /// call is repeated with [GoogleSignUp] details.
  Future<TokenResponse> googleSignIn(String idToken, {GoogleSignUp? signUp}) =>
      _call(_dio.post('$_b/auth/google', data: {'idToken': idToken, ...?signUp?.toJson()}), (d) => TokenResponse.fromJson(_j(d)));

  /// Sign in with Apple: the same flow as [googleSignIn] (APPLE_SIGNUP_REQUIRED for a new account), with Apple's
  /// identity token.
  Future<TokenResponse> appleSignIn(String identityToken, {GoogleSignUp? signUp}) =>
      _call(_dio.post('$_b/auth/apple', data: {'idToken': identityToken, ...?signUp?.toJson()}), (d) => TokenResponse.fromJson(_j(d)));

  /// Whether Sign in with Apple is on; simulated on test servers (any email).
  Future<({bool enabled, bool simulated})> appleConfig() => _call(
    _dio.get('$_b/auth/apple/config'),
    (d) => (enabled: (d as Json)['enabled'] == true, simulated: d['simulated'] == true),
  );

  /// Deletes the signed-in account for good (409 ACTIVE_REFERRALS while a referral is under way).
  /// [appleAuthorizationCode]: a fresh code from Apple's sheet, so the server can revoke the Apple tokens too.
  Future<void> deleteAccount({String? appleAuthorizationCode}) =>
      _void(_dio.delete('$_b/me', data: {'appleAuthorizationCode': ?appleAuthorizationCode}));

  /// A few unused nicknames like "Ginger Cat" (referrers).
  Future<List<String>> nicknameSuggestions() =>
      _call(_dio.get('$_b/referrer/nickname-suggestions'), (d) => [for (final s in d as List) '$s']);

  /// The OAuth client id for Google sign-in, or null when it is off on this server.
  Future<String?> googleConfig() => _call(_dio.get('$_b/auth/google/config'), (d) => (d as Json)['clientId'] as String?);

  /// Act as [role]; the first switch to a role creates its profile. Returns tokens for that role
  /// (the refresh token rotates like on /auth/refresh).
  Future<TokenResponse> switchRole(Role role) =>
      _call(_dio.post('$_b/auth/switch-role', data: {'role': role.wire}), (d) => TokenResponse.fromJson(_j(d)));

  /// Revokes every session of the user. Never retried through a refresh.
  Future<void> logout() => _void(_dio.post('$_b/auth/logout', options: Options(extra: {noRefresh: true})));
  Future<Me> me() => _call(_dio.get('$_b/me'), (d) => Me.fromJson(_j(d)));

  // ---- password, email confirmation, account review
  /// Emails a link to choose a new password. Same answer whether or not the email has an account.
  Future<void> forgotPassword(String email) => _void(_dio.post('$_b/auth/password/forgot', data: {'email': email}));

  /// [token] from the emailed link (one use). Signs out every session.
  Future<void> resetPassword(String token, String newPassword) =>
      _void(_dio.post('$_b/auth/password/reset', data: {'token': token, 'newPassword': newPassword}));

  /// [token] from the confirmation email. No sign-in needed.
  Future<void> verifyEmail(String token) => _void(_dio.post('$_b/auth/email/verify', data: {'token': token}));

  /// Sends the confirmation link again (409 EMAIL_ALREADY_VERIFIED when done).
  Future<void> resendVerification() => _void(_dio.post('$_b/me/email/verification'));

  /// [currentPassword] is needed unless the account has none yet (created with Google).
  Future<void> changePassword({String? currentPassword, required String newPassword}) =>
      _void(_dio.post('$_b/me/password', data: _q({'currentPassword': currentPassword, 'newPassword': newPassword})));

  /// Sign-up step 1: link a Google account with the same address (confirms the email).
  Future<Me> linkGoogle(String idToken) => _call(_dio.post('$_b/me/google', data: {'idToken': idToken}), (d) => Me.fromJson(_j(d)));

  /// After fixing the profile: ask for the account review again.
  Future<Me> reviewAgain() => _call(_dio.post('$_b/me/review-again'), (d) => Me.fromJson(_j(d)));

  // ---- LinkedIn (sign-up step 2)
  Future<LinkedinState> linkedin() => _call(_dio.get('$_b/me/linkedin'), (d) => LinkedinState.fromJson(_j(d)));

  /// Add or change the profile (409 LINKEDIN_LOCKED once verified, LINKEDIN_TAKEN).
  Future<LinkedinState> setLinkedin(String url) =>
      _call(_dio.put('$_b/me/linkedin', data: {'linkedinUrl': url}), (d) => LinkedinState.fromJson(_j(d)));

  /// A 6-digit code to send from the LinkedIn profile to our page; our team confirms it.
  Future<LinkedinState> startLinkedin() => _call(_dio.post('$_b/me/linkedin/verification'), (d) => LinkedinState.fromJson(_j(d)));

  // ---- profiles
  Future<CandidateProfile> getCandidateProfile() => _call(_dio.get('$_b/candidate/profile'), (d) => CandidateProfile.fromJson(_j(d)));
  Future<CandidateProfile> updateCandidateProfile({String? fullName, int? photoFileId}) => _call(
    _dio.put('$_b/candidate/profile', data: _q({'fullName': fullName, 'photoFileId': photoFileId})),
    (d) => CandidateProfile.fromJson(_j(d)),
  );

  // ---- CV links (listCvs / addCv / updateCv / deleteCv)
  Future<List<Cv>> listCvs() => _call(_dio.get('$_b/candidate/cvs'), (d) => _l(d, Cv.fromJson));
  Future<Cv> addCv(String label, String url) =>
      _call(_dio.post('$_b/candidate/cvs', data: {'label': label, 'url': url}), (d) => Cv.fromJson(_j(d)));
  Future<Cv> updateCv(int id, String label, String url) =>
      _call(_dio.put('$_b/candidate/cvs/$id', data: {'label': label, 'url': url}), (d) => Cv.fromJson(_j(d)));
  Future<void> deleteCv(int id) => _void(_dio.delete('$_b/candidate/cvs/$id'));
  Future<List<Interest>> getInterests() => _call(_dio.get('$_b/candidate/interests'), (d) => _l(d, Interest.fromJson));
  Future<List<Interest>> replaceInterests(List<Interest> interests) => _call(
    _dio.put(
      '$_b/candidate/interests',
      data: {
        'interests': [for (final i in interests) i.toJson()],
      },
    ),
    (d) => _l(d, Interest.fromJson),
  );
  Future<PointsBalance> getPoints() => _call(_dio.get('$_b/candidate/points'), (d) => PointsBalance.fromJson(_j(d)));
  Future<ReferrerProfile> getReferrerProfile() => _call(_dio.get('$_b/referrer/profile'), (d) => ReferrerProfile.fromJson(_j(d)));
  Future<ReferrerProfile> updateReferrerProfile(UpdateReferrerProfile body) =>
      _call(_dio.put('$_b/referrer/profile', data: body.toJson()), (d) => ReferrerProfile.fromJson(_j(d)));
  Future<PayoutPreview> payoutPreview({num? price}) =>
      _call(_dio.get('$_b/referrer/payout-preview', queryParameters: _q({'price': price})), (d) => PayoutPreview.fromJson(_j(d)));

  // ---- files
  Future<FileInfo> uploadFile(FilePurpose purpose, MultipartFile file, {ProgressCallback? onSendProgress, CancelToken? cancelToken}) =>
      _call(
        _dio.post(
          '$_b/files',
          queryParameters: {'purpose': purpose.wire},
          data: FormData.fromMap({'file': file}),
          onSendProgress: onSendProgress,
          cancelToken: cancelToken,
        ),
        (d) => FileInfo.fromJson(_j(d)),
      );

  /// Signed URL, valid for 5 minutes.
  Future<DownloadUrl> fileDownloadUrl(int id) => _call(_dio.get('$_b/files/$id/download-url'), (d) => DownloadUrl.fromJson(_j(d)));

  // ---- companies, verification
  Future<List<Company>> searchCompanies({String? q}) =>
      _call(_dio.get('$_b/companies', queryParameters: _q({'q': q})), (d) => _l(d, Company.fromJson));
  Future<Company> getCompany(int id) => _call(_dio.get('$_b/companies/$id'), (d) => Company.fromJson(_j(d)));
  Future<Verification> currentVerification() => _call(_dio.get('$_b/referrer/verification'), (d) => Verification.fromJson(_j(d)));

  /// Give [companyId] (picked from the search) or [companyName] (added as a new, waiting company if none matches).
  /// [linkedinUrl] only when the account has no LinkedIn profile yet: the same check verifies it.
  Future<Verification> startVerification({
    int? companyId,
    String? companyName,
    required String roleTitle,
    bool? showRoleTitle,
    String? linkedinUrl,
  }) => _call(
    _dio.post(
      '$_b/referrer/verification',
      data: _q({
        'companyId': companyId,
        'companyName': companyId == null ? companyName : null,
        'roleTitle': roleTitle,
        'showRoleTitle': showRoleTitle,
        'linkedinUrl': linkedinUrl,
      }),
    ),
    (d) => Verification.fromJson(_j(d)),
  );

  // ---- job categories, skills
  Future<Taxonomy> taxonomy() => _call(_dio.get('$_b/taxonomy'), (d) => Taxonomy.fromJson(_j(d)));

  /// Skills matching any spelling (springboot, k8s); with no [q] and a [specialization], the typical ones.
  Future<List<SkillSuggestion>> suggestSkills({String? q, String? specialization}) => _call(
    _dio.get('$_b/skills', queryParameters: _q({'q': q, 'specialization': specialization})),
    (d) => _l(d, SkillSuggestion.fromJson),
  );
  Future<SkillCheck> checkSkill(String name) =>
      _call(_dio.get('$_b/skills/check', queryParameters: {'name': name}), (d) => SkillCheck.fromJson(_j(d)));

  /// Broader, narrower and related skills, for the hint under a skill search.
  Future<SkillGraph> skillGraph(String name) =>
      _call(_dio.get('$_b/skills/graph', queryParameters: {'name': name}), (d) => SkillGraph.fromJson(_j(d)));

  // ---- opportunities & offers
  Future<Page<Opportunity>> searchOpportunities({
    String? q,
    int? companyId,
    String? field,
    String? specialization,
    String? industry,
    String? skill,
    String? seniority,
    WorkMode? workMode,
    EmploymentType? employmentType,
    String? location,
    int page = 0,
    int size = 20,
  }) => _call(
    _dio.get(
      '$_b/opportunities',
      queryParameters: _q({
        'q': q,
        'companyId': companyId,
        'field': field,
        'specialization': specialization,
        'industry': industry,
        'skill': skill,
        'seniority': seniority,
        'workMode': workMode?.wire,
        'employmentType': employmentType?.wire,
        'location': location,
        'page': page,
        'size': size,
      }),
    ),
    (d) => Page.fromJson(_j(d), Opportunity.fromJson),
  );
  Future<Opportunity> createOpportunity(CreateOpportunity body) =>
      _call(_dio.post('$_b/opportunities', data: body.toJson()), (d) => Opportunity.fromJson(_j(d)));
  Future<Opportunity> getOpportunity(int id) => _call(_dio.get('$_b/opportunities/$id'), (d) => Opportunity.fromJson(_j(d)));

  /// While colleagues still refer on the post, the creator only withdraws their own offer and the post passes on.
  Future<WithdrawResult> deleteOpportunity(int id) => _call(_dio.delete('$_b/opportunities/$id'), WithdrawResult.fromJson);
  Future<List<OfferCard>> listOffers(int opportunityId) =>
      _call(_dio.get('$_b/opportunities/$opportunityId/offers'), (d) => _l(d, OfferCard.fromJson));
  Future<OfferCard> joinOpportunity(int opportunityId, {num? price, required int capacity, CapacityMode? capacityMode}) => _call(
    _dio.post(
      '$_b/opportunities/$opportunityId/offers',
      data: _q({'price': price, 'capacity': capacity, 'capacityMode': capacityMode?.apiName}),
    ),
    (d) => OfferCard.fromJson(_j(d)),
  );
  Future<List<MyOffer>> myOffers() => _call(_dio.get('$_b/referrer/offers'), (d) => _l(d, MyOffer.fromJson));
  Future<OfferCard> updateOffer(int offerId, {num? price, int? capacity, CapacityMode? capacityMode}) => _call(
    _dio.patch('$_b/offers/$offerId', data: _q({'price': price, 'capacity': capacity, 'capacityMode': capacityMode?.apiName})),
    (d) => OfferCard.fromJson(_j(d)),
  );

  /// The post stays while a colleague still refers on it.
  Future<WithdrawResult> deleteOffer(int offerId) => _call(_dio.delete('$_b/offers/$offerId'), WithdrawResult.fromJson);
  Future<ClearResult> clearOffer(int offerId) => _call(_dio.post('$_b/offers/$offerId/clear'), (d) => ClearResult.fromJson(_j(d)));

  // ---- requests
  /// [as]: [Role.candidate] = requests I sent, [Role.referrer] = requests I received (no switching needed).
  Future<List<RequestView>> listRequests({Role? as, List<RequestStatus>? status, int page = 0, int size = 50}) => _call(
    _dio.get(
      '$_b/requests',
      queryParameters: _q({
        'as': as?.wire,
        'status': status == null || status.isEmpty ? null : [for (final s in status) s.wire],
        'page': page,
        'size': size,
      }),
    ),
    (d) => _l(d, RequestView.fromJson),
  );
  Future<RequestView> createRequest(CreateRequest body) =>
      _call(_dio.post('$_b/requests', data: body.toJson()), (d) => RequestView.fromJson(_j(d)));
  Future<RequestView> getRequest(int id) => _call(_dio.get('$_b/requests/$id'), (d) => RequestView.fromJson(_j(d)));
  Future<List<HistoryEntry>> requestHistory(int id) => _call(_dio.get('$_b/requests/$id/history'), (d) => _l(d, HistoryEntry.fromJson));
  Future<RequestView> openRequest(int id) => _request(_dio.post('$_b/requests/$id/open'));
  Future<RequestView> acceptRequest(int id) => _request(_dio.post('$_b/requests/$id/accept'));
  Future<RequestView> rejectRequest(int id, RejectionReason reason, {String? feedback}) =>
      _request(_dio.post('$_b/requests/$id/reject', data: _q({'reason': reason.wire, 'feedback': feedback})));
  Future<RequestView> markReferred(int id, {int? proofFileId}) =>
      _request(_dio.post('$_b/requests/$id/referred', data: _q({'proofFileId': proofFileId})));
  Future<RequestView> extendRequest(int id) => _request(_dio.post('$_b/requests/$id/extend'));
  Future<RequestView> cannotRefer(int id) => _request(_dio.post('$_b/requests/$id/cannot-refer'));
  Future<RequestView> markInterview(int id) => _request(_dio.post('$_b/requests/$id/interview'));
  Future<RequestView> confirmInterview(int id) => _request(_dio.post('$_b/requests/$id/interview/confirm'));

  /// The job seeker answers "Any news from the company?": INTERVIEW, NOT_YET or REJECTED.
  Future<RequestView> answerStatusCheck(int id, String answer) =>
      _request(_dio.post('$_b/requests/$id/status-check', data: {'answer': answer}));

  Future<RequestView> _request(Future<Response<dynamic>> r) => _call(r, (d) => RequestView.fromJson(_j(d)));

  // ---- notifications & devices
  /// Chat messages are left out: they live in the chat tab (and still arrive as push alerts).
  Future<List<AppNotification>> listNotifications({int page = 0, int size = 30}) => _call(
    _dio.get('$_b/notifications', queryParameters: {'page': page, 'size': size, 'withoutChat': true}),
    (d) => _l(d, AppNotification.fromJson),
  );
  Future<int> unreadCount() => _call(
    _dio.get('$_b/notifications/unread-count', queryParameters: {'withoutChat': true}),
    (d) => ((d as Json)['count'] as num? ?? 0).toInt(),
  );
  Future<void> markNotificationRead(int id) => _void(_dio.post('$_b/notifications/$id/read'));
  Future<void> markAllNotificationsRead() => _void(_dio.post('$_b/notifications/read-all'));
  /// [lang] (en or ar) is the language this phone's push notifications come in.
  Future<void> registerDevice(String token, DevicePlatform platform, String lang) =>
      _void(_dio.post('$_b/devices', data: {'token': token, 'platform': platform.wire, 'lang': lang}));
  Future<void> unregisterDevice(String token) => _void(_dio.delete('$_b/devices/${Uri.encodeComponent(token)}'));

  // ---- chat & proofs
  Future<List<ChatMessage>> listChat(int requestId, {int? afterId}) =>
      _call(_dio.get('$_b/requests/$requestId/chat', queryParameters: _q({'afterId': afterId})), (d) => _l(d, ChatMessage.fromJson));
  Future<ChatMessage> sendChat(int requestId, {String? body, int? attachmentFileId}) => _call(
    _dio.post('$_b/requests/$requestId/chat', data: _q({'body': body, 'attachmentFileId': attachmentFileId})),
    (d) => ChatMessage.fromJson(_j(d)),
  );
  Future<ChatMessage> editChat(int requestId, int messageId, String body) =>
      _call(_dio.patch('$_b/requests/$requestId/chat/$messageId', data: {'body': body}), (d) => ChatMessage.fromJson(_j(d)));
  Future<ChatMessage> deleteChat(int requestId, int messageId) =>
      _call(_dio.delete('$_b/requests/$requestId/chat/$messageId'), (d) => ChatMessage.fromJson(_j(d)));
  Future<void> markChatRead(int requestId, int lastMessageId) =>
      _void(_dio.post('$_b/requests/$requestId/chat/read', data: {'lastMessageId': lastMessageId}));
  /// Chats on one side only ([as]: job seeker or referrer): each side keeps its own conversations.
  Future<List<ChatSummary>> listChats({Role? as}) =>
      _call(_dio.get('$_b/chats', queryParameters: _q({'as': as?.wire})), (d) => _l(d, ChatSummary.fromJson));
  Future<int> chatUnreadCount({Role? as}) => _call(
    _dio.get('$_b/chats/unread-count', queryParameters: _q({'as': as?.wire})),
    (d) => ((d as Json)['count'] as num? ?? 0).toInt(),
  );

  /// The main job categories (field codes) the person works in; the jobs list starts filtered to them.
  Future<List<String>> myCategories() => _call(
    _dio.get('$_b/me/categories'),
    (d) => [for (final c in ((d as Json)['categories'] as List? ?? const [])) '$c'],
  );
  Future<List<String>> saveMyCategories(List<String> codes) => _call(
    _dio.put('$_b/me/categories', data: {'categories': codes}),
    (d) => [for (final c in ((d as Json)['categories'] as List? ?? const [])) '$c'],
  );
  Future<List<Proof>> listProofs(int requestId) => _call(_dio.get('$_b/requests/$requestId/proofs'), (d) => _l(d, Proof.fromJson));

  /// Only REFERRAL and INTERVIEW proofs go through here; payment/commission proofs have their own calls.
  Future<Proof> addProof(int requestId, ProofType type, int fileId) =>
      _call(_dio.post('$_b/requests/$requestId/proofs', data: {'type': type.wire, 'fileId': fileId}), (d) => Proof.fromJson(_j(d)));

  // ---- payments
  Future<Payment> getPayment(int requestId) => _payment(_dio.get('$_b/requests/$requestId/payment'));
  Future<Payment> markPaid(int requestId, int fileId) =>
      _payment(_dio.post('$_b/requests/$requestId/payment/mark-paid', data: {'fileId': fileId}));
  Future<Payment> confirmPaymentReceived(int requestId) => _payment(_dio.post('$_b/requests/$requestId/payment/confirm'));
  Future<Payment> remindCandidate(int requestId) => _payment(_dio.post('$_b/requests/$requestId/payment/remind'));
  Future<List<Commission>> myCommissions() => _call(_dio.get('$_b/referrer/commissions'), (d) => _l(d, Commission.fromJson));
  Future<Commission> uploadCommissionProof(int id, int fileId) =>
      _call(_dio.post('$_b/referrer/commissions/$id/proof', data: {'fileId': fileId}), (d) => Commission.fromJson(_j(d)));

  Future<Payment> _payment(Future<Response<dynamic>> r) => _call(r, (d) => Payment.fromJson(_j(d)));

  // ---- reports
  Future<Report> createReport(int requestId, ReportReason reason, String description, {List<int> attachmentFileIds = const []}) => _call(
    _dio.post(
      '$_b/requests/$requestId/reports',
      data: {'reason': reason.wire, 'description': description, 'attachmentFileIds': attachmentFileIds},
    ),
    (d) => Report.fromJson(_j(d)),
  );
  Future<Report> disputeInterview(int requestId, {String? description}) =>
      _call(_dio.post('$_b/requests/$requestId/interview/dispute', data: _q({'description': description})), (d) => Report.fromJson(_j(d)));

  // ---- help and feedback (settings)
  /// [kind]: PROBLEM, SUGGESTION or OTHER. [platform]: ios, android or web.
  Future<void> sendFeedback(String kind, String message, {int? screenshotFileId, String? platform}) => _void(
    _dio.post('$_b/feedback', data: _q({'kind': kind, 'message': message, 'screenshotFileId': screenshotFileId, 'platform': platform})),
  );

  /// What I sent from Settings, newest first, with our replies.
  Future<List<Json>> myFeedback() => _call(_dio.get('$_b/feedback/mine'), (d) => [for (final e in d as List) e as Json]);

  /// I opened "Your messages": the replies aren't new any more.
  Future<void> markFeedbackSeen() => _void(_dio.post('$_b/feedback/mine/seen'));

  /// Our Instagram and Facebook pages ("Follow us"), as the admins set them; a missing one is not shown.
  Future<({String? instagram, String? facebook})> publicLinks() => _call(_dio.get('$_b/public/links'), (d) {
    final j = _j(d);
    return (instagram: j['instagram'] as String?, facebook: j['facebook'] as String?);
  });
}

/// Request option: never answer a 401 on this call with a token refresh.
const noRefresh = 'noRefresh';
