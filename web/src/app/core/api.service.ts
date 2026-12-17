import { HttpClient, HttpParams } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import {
  LinkedinState, CapacityMode, WithdrawResult, AdminCompany, Approval, AccountRejectReason, Cv, AdminVerification, AppNotification, CandidateProfile, Company, CreateOpportunity, CreateRequest, DownloadUrl,
  FileInfo, FilePurpose, HistoryEntry, Interest, Me, MyOffer, OfferCard, Opportunity, Page, PayoutPreview,
  PointsBalance, ReferrerProfile, RegisterRequest, GoogleAuthRequest, RejectionReason, RequestStatus, RequestView, TokenResponse,
  Verification, ChatMessage, ChatSummary, ReadReceipt, Proof, ProofType, Payment, PaymentStatus, PayoutMode, Commission, CommissionStatus,
  Report, ReportReason, ReportStatus, ReportAction, ReportCase, AdminUser, AdminStats, Role, BlacklistEntry, AdminInvite,
  Feedback, FeedbackStatus, AdminFeedback,
} from './api.models';

const B = '/api/v1';

function params(obj: Record<string, unknown>): HttpParams {
  let p = new HttpParams();
  for (const [k, v] of Object.entries(obj)) {
    if (v === undefined || v === null || v === '') continue;
    if (Array.isArray(v)) v.forEach(x => (p = p.append(k, String(x))));
    else p = p.set(k, String(v));
  }
  return p;
}

/** One method per operationId in /api/openapi.yaml. */
/** Every filter is optional; the ones given must all match. Category values are codes from GET /taxonomy. */
export interface OpportunityFilters {
  q?: string; field?: string; specialization?: string; industry?: string; skill?: string; companyId?: number;
  seniority?: string; workMode?: string; employmentType?: string; location?: string;
}

@Injectable({ providedIn: 'root' })
export class Api {
  private http = inject(HttpClient);

  // auth
  register(body: RegisterRequest) { return this.http.post<TokenResponse>(`${B}/auth/register`, body); }
  login(username: string, password: string) { return this.http.post<TokenResponse>(`${B}/auth/login`, { username, password }); }
  /** The private admin sign-in page: is the key in its address right (404 if not)? Then admins sign in there. */
  adminEntry(key: string) { return this.http.post<void>(`${B}/auth/admin/entry`, { key }); }
  adminGoogle(key: string, idToken: string) { return this.http.post<TokenResponse>(`${B}/auth/admin/google`, { key, idToken }); }
  adminLogin(key: string, username: string, password: string) { return this.http.post<TokenResponse>(`${B}/auth/admin/login`, { key, username, password }); }
  google(body: GoogleAuthRequest) { return this.http.post<TokenResponse>(`${B}/auth/google`, body); }
  switchRole(role: Role) { return this.http.post<TokenResponse>(`${B}/auth/switch-role`, { role }); }
  googleConfig() { return this.http.get<{ clientId: string | null }>(`${B}/auth/google/config`); }
  /** The refresh token travels as an HttpOnly cookie; nothing to send in the body. */
  refresh() { return this.http.post<TokenResponse>(`${B}/auth/refresh`, {}); }
  logout() { return this.http.post<void>(`${B}/auth/logout`, {}); }
  me() { return this.http.get<Me>(`${B}/me`); }
  /** After fixing a profile that wasn't approved: back to the admin's queue. */
  reviewAgain() { return this.http.post<Me>(`${B}/me/review-again`, {}); }
  forgotPassword(email: string) { return this.http.post<void>(`${B}/auth/password/forgot`, { email }); }
  resetPassword(token: string, newPassword: string) { return this.http.post<void>(`${B}/auth/password/reset`, { token, newPassword }); }
  verifyEmail(token: string) { return this.http.post<void>(`${B}/auth/email/verify`, { token }); }
  resendVerification() { return this.http.post<void>(`${B}/me/email/verification`, {}); }
  /** Link a Google account with the same address: confirms the email (sign-up step 1). */
  linkGoogle(idToken: string) { return this.http.post<Me>(`${B}/me/google`, { idToken }); }
  /** Sign-up step 2, LinkedIn: independent of the email step. */
  linkedin() { return this.http.get<LinkedinState>(`${B}/me/linkedin`); }
  setLinkedin(linkedinUrl: string) { return this.http.put<LinkedinState>(`${B}/me/linkedin`, { linkedinUrl }); }
  startLinkedin() { return this.http.post<LinkedinState>(`${B}/me/linkedin/verification`, {}); }
  changePassword(currentPassword: string | null, newPassword: string) {
    return this.http.post<void>(`${B}/me/password`, { currentPassword, newPassword });
  }
  nicknameSuggestions() { return this.http.get<string[]>(`${B}/referrer/nickname-suggestions`); }

  // profiles
  candidateProfile() { return this.http.get<CandidateProfile>(`${B}/candidate/profile`); }
  cvs() { return this.http.get<Cv[]>(`${B}/candidate/cvs`); }
  addCv(body: { label: string; url: string }) { return this.http.post<Cv>(`${B}/candidate/cvs`, body); }
  updateCv(id: number, body: { label: string; url: string }) { return this.http.put<Cv>(`${B}/candidate/cvs/${id}`, body); }
  deleteCv(id: number) { return this.http.delete<void>(`${B}/candidate/cvs/${id}`); }
  updateCandidateProfile(body: { fullName?: string; photoFileId?: number }) {
    return this.http.put<CandidateProfile>(`${B}/candidate/profile`, body);
  }
  interests() { return this.http.get<Interest[]>(`${B}/candidate/interests`); }
  replaceInterests(interests: Interest[]) { return this.http.put<Interest[]>(`${B}/candidate/interests`, { interests }); }
  points() { return this.http.get<PointsBalance>(`${B}/candidate/points`); }
  referrerProfile() { return this.http.get<ReferrerProfile>(`${B}/referrer/profile`); }
  updateReferrerProfile(body: Partial<Pick<ReferrerProfile, 'fullName' | 'photoFileId' | 'nickname' | 'nickPhotoFileId' | 'displayMode' | 'payoutMode' | 'instapayNumber' | 'instapayName' | 'showRoleTitle'>>) {
    return this.http.put<ReferrerProfile>(`${B}/referrer/profile`, body);
  }
  payoutPreview(price?: number) { return this.http.get<PayoutPreview>(`${B}/referrer/payout-preview`, { params: params({ price }) }); }

  // files
  upload(purpose: FilePurpose, file: File) {
    const form = new FormData();
    form.append('file', file);
    return this.http.post<FileInfo>(`${B}/files`, form, { params: params({ purpose }) });
  }
  downloadUrl(id: number) { return this.http.get<DownloadUrl>(`${B}/files/${id}/download-url`); }

  // verification
  currentVerification() { return this.http.get<Verification>(`${B}/referrer/verification`); }
  /** companyId: a company picked from the search; otherwise companyName (matched ignoring case, or added). */
  startVerification(body: { companyId?: number; companyName?: string; roleTitle: string; showRoleTitle?: boolean; linkedinUrl?: string }) {
    return this.http.post<Verification>(`${B}/referrer/verification`, body);
  }

  // opportunities
  companies(q?: string) { return this.http.get<Company[]>(`${B}/companies`, { params: params({ q }) }); }
  searchOpportunities(f: OpportunityFilters & { page?: number; size?: number }) {
    return this.http.get<Page<Opportunity>>(`${B}/opportunities`, { params: params({ ...f }) });
  }
  opportunity(id: number) { return this.http.get<Opportunity>(`${B}/opportunities/${id}`); }
  createOpportunity(body: CreateOpportunity) { return this.http.post<Opportunity>(`${B}/opportunities`, body); }
  deleteOpportunity(id: number) { return this.http.delete<WithdrawResult>(`${B}/opportunities/${id}`); }
  offers(opportunityId: number) { return this.http.get<OfferCard[]>(`${B}/opportunities/${opportunityId}/offers`); }
  joinOpportunity(opportunityId: number, body: { price?: number; capacity: number; capacityMode?: CapacityMode }) {
    return this.http.post<OfferCard>(`${B}/opportunities/${opportunityId}/offers`, body);
  }
  myOffers() { return this.http.get<MyOffer[]>(`${B}/referrer/offers`); }
  updateOffer(offerId: number, body: { price?: number; capacity?: number; capacityMode?: CapacityMode }) { return this.http.patch<OfferCard>(`${B}/offers/${offerId}`, body); }
  deleteOffer(offerId: number) { return this.http.delete<WithdrawResult>(`${B}/offers/${offerId}`); }
  clearOffer(offerId: number) {
    return this.http.post<{ offerId: number; closedRequests: number; postRemoved: boolean; othersReferring: number }>(`${B}/offers/${offerId}/clear`, {});
  }

  // requests
  /** as=CANDIDATE: requests I made; as=REFERRER: requests I received. */
  requests(as: 'CANDIDATE' | 'REFERRER', status?: RequestStatus[], page = 0, size = 50) {
    return this.http.get<RequestView[]>(`${B}/requests`, { params: params({ as, status, page, size }) });
  }
  createRequest(body: CreateRequest) { return this.http.post<RequestView>(`${B}/requests`, body); }
  request(id: number) { return this.http.get<RequestView>(`${B}/requests/${id}`); }
  history(id: number) { return this.http.get<HistoryEntry[]>(`${B}/requests/${id}/history`); }
  openRequest(id: number) { return this.http.post<RequestView>(`${B}/requests/${id}/open`, {}); }
  accept(id: number) { return this.http.post<RequestView>(`${B}/requests/${id}/accept`, {}); }
  reject(id: number, reason: RejectionReason, feedback?: string) {
    return this.http.post<RequestView>(`${B}/requests/${id}/reject`, { reason, feedback });
  }
  extendRequest(id: number) { return this.http.post<RequestView>(`${B}/requests/${id}/extend`, {}); }
  cannotRefer(id: number) { return this.http.post<RequestView>(`${B}/requests/${id}/cannot-refer`, {}); }
  markReferred(id: number) { return this.http.post<RequestView>(`${B}/requests/${id}/referred`, {}); }
  markInterview(id: number) { return this.http.post<RequestView>(`${B}/requests/${id}/interview`, {}); }
  confirmInterview(id: number) { return this.http.post<RequestView>(`${B}/requests/${id}/interview/confirm`, {}); }

  // notifications
  notifications(page = 0, size = 30) { return this.http.get<AppNotification[]>(`${B}/notifications`, { params: params({ page, size }) }); }
  unreadCount() { return this.http.get<{ count: number }>(`${B}/notifications/unread-count`); }
  markRead(id: number) { return this.http.post<void>(`${B}/notifications/${id}/read`, {}); }
  markAllRead() { return this.http.post<void>(`${B}/notifications/read-all`, {}); }

  // admin
  verificationQueue() { return this.http.get<AdminVerification[]>(`${B}/admin/verifications`); }
  approveVerification(id: number) { return this.http.post<AdminVerification>(`${B}/admin/verifications/${id}/approve`, {}); }
  rejectVerification(id: number, reason: string) { return this.http.post<AdminVerification>(`${B}/admin/verifications/${id}/reject`, { reason }); }
  settings() { return this.http.get<Record<string, string>>(`${B}/admin/settings`); }

  // ---- phase 5: chat + proofs
  chat(requestId: number, afterId?: number) { return this.http.get<ChatMessage[]>(`${B}/requests/${requestId}/chat`, { params: params({ afterId }) }); }
  editChat(requestId: number, messageId: number, body: string) {
    return this.http.patch<ChatMessage>(`${B}/requests/${requestId}/chat/${messageId}`, { body });
  }
  deleteChat(requestId: number, messageId: number) {
    return this.http.delete<ChatMessage>(`${B}/requests/${requestId}/chat/${messageId}`);
  }
  markChatRead(requestId: number, lastMessageId?: number) {
    return this.http.post<ReadReceipt>(`${B}/requests/${requestId}/chat/read`, { lastMessageId });
  }
  /** Conversations on one side only (`as`): a referrer's chats never mix with the ones they have as a job seeker. */
  /** The main job fields I work in (codes); the jobs list starts filtered to them. */
  myCategories() { return this.http.get<{ categories: string[] }>(`${B}/me/categories`); }
  saveMyCategories(categories: string[]) { return this.http.put<{ categories: string[] }>(`${B}/me/categories`, { categories }); }
  chats(as?: Role) { return this.http.get<ChatSummary[]>(`${B}/chats`, { params: params({ as }) }); }
  chatUnread(as?: Role) { return this.http.get<{ count: number }>(`${B}/chats/unread-count`, { params: params({ as }) }); }
  sendChat(requestId: number, body?: string, attachmentFileId?: number) {
    return this.http.post<ChatMessage>(`${B}/requests/${requestId}/chat`, { body, attachmentFileId });
  }
  proofs(requestId: number) { return this.http.get<Proof[]>(`${B}/requests/${requestId}/proofs`); }
  addProof(requestId: number, type: ProofType, fileId: number) { return this.http.post<Proof>(`${B}/requests/${requestId}/proofs`, { type, fileId }); }

  // ---- phase 6: payments
  payment(requestId: number) { return this.http.get<Payment>(`${B}/requests/${requestId}/payment`); }
  markPaid(requestId: number, fileId: number) { return this.http.post<Payment>(`${B}/requests/${requestId}/payment/mark-paid`, { fileId }); }
  confirmPaymentReceived(requestId: number) { return this.http.post<Payment>(`${B}/requests/${requestId}/payment/confirm`, {}); }
  remindCandidate(requestId: number) { return this.http.post<Payment>(`${B}/requests/${requestId}/payment/remind`, {}); }
  myCommissions() { return this.http.get<Commission[]>(`${B}/referrer/commissions`); }
  uploadCommissionProof(id: number, fileId: number) { return this.http.post<Commission>(`${B}/referrer/commissions/${id}/proof`, { fileId }); }

  // ---- phase 7: reports
  createReport(requestId: number, reason: ReportReason, description: string, attachmentFileIds: number[]) {
    return this.http.post<Report>(`${B}/requests/${requestId}/reports`, { reason, description, attachmentFileIds });
  }
  disputeInterview(requestId: number, description?: string) {
    return this.http.post<Report>(`${B}/requests/${requestId}/interview/dispute`, { description });
  }

  // ---- admin (phases 6-7)
  adminPayments(status?: PaymentStatus, mode?: PayoutMode) { return this.http.get<Payment[]>(`${B}/admin/payments`, { params: params({ status, mode }) }); }
  adminConfirmPayment(id: number) { return this.http.post<Payment>(`${B}/admin/payments/${id}/confirm`, {}); }
  adminPayout(id: number, reference: string) { return this.http.post<Payment>(`${B}/admin/payments/${id}/payout`, { reference }); }
  adminCommissions(status: CommissionStatus) { return this.http.get<Commission[]>(`${B}/admin/commissions`, { params: params({ status }) }); }
  adminConfirmCommission(id: number) { return this.http.post<Commission>(`${B}/admin/commissions/${id}/confirm`, {}); }
  adminRejectCommission(id: number, reason: string) { return this.http.post<Commission>(`${B}/admin/commissions/${id}/reject`, { reason }); }
  adminReports(status: ReportStatus) { return this.http.get<Report[]>(`${B}/admin/reports`, { params: params({ status }) }); }
  adminFeedback(status: FeedbackStatus) { return this.http.get<AdminFeedback[]>(`${B}/admin/feedback`, { params: params({ status }) }); }
  replyFeedback(id: number, reply: string) { return this.http.post<Feedback>(`${B}/admin/feedback/${id}/reply`, { reply }); }
  feedbackDone(id: number) { return this.http.post<Feedback>(`${B}/admin/feedback/${id}/done`, {}); }
  adminReportCase(id: number) { return this.http.get<ReportCase>(`${B}/admin/reports/${id}`); }
  adminResolveReport(id: number, action: ReportAction, resolution?: string) {
    return this.http.post<Report>(`${B}/admin/reports/${id}/resolve`, { action, resolution });
  }
  adminUsers(f: { q?: string; role?: Role; both?: boolean; approval?: Approval; status?: 'ACTIVE' | 'BLOCKED'; page?: number }) {
    return this.http.get<Page<AdminUser>>(`${B}/admin/users`, { params: params({ ...f, size: 30 }) });
  }
  adminUser(id: number) { return this.http.get<AdminUser>(`${B}/admin/users/${id}`); }
  adminApproveUser(id: number) { return this.http.post<AdminUser>(`${B}/admin/users/${id}/approve`, {}); }
  adminRejectUser(id: number, reason: AccountRejectReason, note?: string) {
    return this.http.post<AdminUser>(`${B}/admin/users/${id}/reject`, { reason, note });
  }
  adminBlock(id: number, reason: string) { return this.http.post<AdminUser>(`${B}/admin/users/${id}/block`, { reason }); }
  adminUnblock(id: number) { return this.http.post<AdminUser>(`${B}/admin/users/${id}/unblock`, {}); }
  adminInvites() { return this.http.get<AdminInvite[]>(`${B}/admin/admin-invites`); }
  inviteAdmin(email: string) { return this.http.post<AdminInvite>(`${B}/admin/admin-invites`, { email }); }
  removeAdminInvite(id: number) { return this.http.delete<void>(`${B}/admin/admin-invites/${id}`); }
  adminBlacklist() { return this.http.get<BlacklistEntry[]>(`${B}/admin/blacklist`); }
  adminCompanies(status?: 'PENDING' | 'APPROVED', q?: string) {
    return this.http.get<AdminCompany[]>(`${B}/admin/companies`, { params: params({ status, q }) });
  }
  adminApproveCompany(id: number) { return this.http.post<AdminCompany>(`${B}/admin/companies/${id}/approve`, {}); }
  adminRenameCompany(id: number, name: string) { return this.http.put<AdminCompany>(`${B}/admin/companies/${id}`, { name }); }
  /** "" clears it. */
  adminSetCompanyIndustry(id: number, industry: string) { return this.http.put<AdminCompany>(`${B}/admin/companies/${id}`, { industry }); }
  company(id: number) { return this.http.get<Company>(`${B}/companies/${id}`); }
  adminStats() { return this.http.get<AdminStats>(`${B}/admin/stats`); }
  updateSettings(values: Record<string, string>) { return this.http.put<Record<string, string>>(`${B}/admin/settings`, values); }
}
