import { Label } from './taxonomy.service';
// Typed mirror of /api/openapi.yaml. Keep in sync with the contract.

export type Role = 'CANDIDATE' | 'REFERRER' | 'ADMIN';
export type RequestStatus =
  | 'REQUESTED' | 'UNDER_REVIEW' | 'ACCEPTED' | 'REFERRED' | 'INTERVIEW_SCHEDULED' | 'PAID' | 'COMPLETED'
  | 'REJECTED' | 'EXPIRED' | 'CLOSED_BY_REFERRER' | 'OPPORTUNITY_DELETED' | 'NOT_SELECTED' | 'CANCELLED';
export type RejectionReason = 'CV_NOT_MATCH' | 'ROLE_NOT_APPLICABLE' | 'CV_NEEDS_IMPROVEMENT' | 'OTHER';
export type ActorType = 'CANDIDATE' | 'REFERRER' | 'ADMIN' | 'SYSTEM';
export type DisplayMode = 'PUBLIC' | 'ANONYMOUS';
export type PayoutMode = 'DIRECT' | 'PLATFORM';
export type VerificationStatus = 'UNVERIFIED' | 'PENDING_VERIFICATION' | 'VERIFIED' | 'VERIFICATION_REJECTED';
export type FilePurpose = 'PHOTO' | 'PROOF' | 'CHAT_ATTACHMENT' | 'REPORT_ATTACHMENT';
export type OfferStatus = 'OPEN' | 'FULL' | 'CLEARED' | 'DELETED';

export const TERMINAL_STATUSES: RequestStatus[] =
  ['REJECTED', 'EXPIRED', 'CLOSED_BY_REFERRER', 'OPPORTUNITY_DELETED', 'NOT_SELECTED', 'COMPLETED', 'CANCELLED'];

export interface ErrorBody { code: string; message: string; fields?: Record<string, string>; }

export interface Me {
  /** role: the role this session acts as; roles: every role the account holds. */
  id: number; role: Role; roles?: Role[]; username: string; /** only for Google accounts */ email?: string; linkedinUrl?: string;
  /** Admin review of the account; reason and note are shown when it was not approved. */
  approvalStatus?: Approval; approvalReason?: AccountRejectReason; approvalNote?: string;
  /** Confirmed from the emailed link; emails are sent only to confirmed addresses. */
  emailVerified?: boolean;
  /** false for accounts created with Google that never set a password. */
  hasPassword?: boolean;
  /** Sign-up step 1 is the email (emailVerified); Google linked confirms it too. */
  googleLinked?: boolean;
  /** Sign-up step 2, independent of the email: the LinkedIn profile and its check. */
  linkedinStatus?: LinkedinStatus;
}
export type LinkedinStatus = 'NOT_ADDED' | 'UNVERIFIED' | 'PENDING' | 'VERIFIED' | 'REJECTED';
/** The LinkedIn step: the profile, its status and the latest check (with the code while it waits). */
export interface LinkedinState { linkedinUrl?: string; status: LinkedinStatus; check?: Verification; }
export type Approval = 'PENDING' | 'APPROVED' | 'REJECTED';
export type AccountRejectReason = 'NAME_MISMATCH' | 'COMPANY_MISMATCH' | 'PHOTO_MISMATCH' | 'LINKEDIN_INVALID'
  | 'NICKNAME_INAPPROPRIATE' | 'NICK_PHOTO_INAPPROPRIATE' | 'FAKE_ACCOUNT' | 'OTHER';
export interface TokenResponse { accessToken: string; refreshToken: string; expiresIn: number; user: Me; }
export interface RegisterRequest {
  username: string; password: string; role: 'CANDIDATE' | 'REFERRER'; fullName: string;
  /** Optional: LinkedIn is its own step after sign-up. */
  linkedinUrl?: string;
  /** Also create the other role: look for a job and refer from one account. */
  bothRoles?: boolean;
}

/** First call: idToken only. A new user sends it again with the sign-up fields. */
export interface GoogleAuthRequest {
  idToken: string; role?: 'CANDIDATE' | 'REFERRER'; username?: string; fullName?: string; linkedinUrl?: string; bothRoles?: boolean;
  /** Referrer sign-up: where they work (company code starts right away) and an optional anonymous nickname. */
  companyId?: number; companyName?: string; roleTitle?: string; showRoleTitle?: boolean; anonymous?: boolean; nickname?: string;
}

export interface CandidateProfile { userId: number; fullName: string; photoFileId?: number; pointsBalance: number; cvs: Cv[]; }
/** A link to one of the job seeker's CVs (e.g. a Google Drive share link) with a name like "Backend Engineer". */
export interface Cv { id: number; label: string; url: string; createdAt: string; }
/** A job alert: everything set must match (role AND company AND technology). */
export interface Interest {
  /** Codes from GET /taxonomy; a specialization implies its field. */
  field?: string | null; specialization?: string | null; industry?: string | null;
  companyId?: number | null; seniority?: string | null; location?: string | null; keyword?: string | null;
}
export interface PointsBalance { balance: number; dailyAllowance: number; nextResetAt: string; locked?: boolean; lockedRequestId?: number | null; }

export interface ReferrerStats {
  requestsAccepted: number; referralsSent: number; reachedInterview: number; interviewRate?: number;
  expiredWithoutAction: number; avgResponseMinutes?: number;
}
export interface PublicReferrer {
  displayName: string; anonymous: boolean; companyName?: string; roleTitle?: string; photoFileId?: number;
  linkedinUrl?: string; verifiedProfile: boolean; verifiedEmployee: boolean; stats: ReferrerStats;
}
export interface ReferrerProfile {
  userId: number; fullName: string; photoFileId?: number; nickname?: string; nickPhotoFileId?: number;
  companyId?: number; companyName?: string; roleTitle?: string;
  displayMode: DisplayMode; verificationStatus: VerificationStatus; payoutMode: PayoutMode; instapayNumber?: string; instapayName?: string;
  /** Show the job title to job seekers (the company is always shown). */
  showRoleTitle: boolean;
  stats: ReferrerStats;
}
export interface PayoutPreview {
  /** The highest fee the admins allow; 0 (free) is always allowed. */
  maxPrice?: number;
  price: number; directCommissionPct: number; directNet: number; platformCommissionPct: number; platformNet: number;
}

export interface FileInfo { id: number; purpose: FilePurpose; originalName: string; mime: string; size: number; }
export interface DownloadUrl { url: string; expiresAt: string; }
/** {@code approved}: false while our team hasn't checked a company someone added. */
export interface Company { id: number; name: string; approved: boolean; industry?: Label | null; }
export interface AdminCompany { id: number; name: string; status: 'PENDING' | 'APPROVED'; createdAt: string; referrers: number; opportunities: number; industry?: Label | null; }

export interface Verification {
  id: number; status: 'PENDING' | 'APPROVED' | 'REJECTED' | 'SUPERSEDED'; otp?: string; platformLinkedinUrl: string;
  /** companyName / roleTitle: only on a referrer's work check (a LinkedIn-only check has none). */
  linkedinUrl: string; companyName?: string; roleTitle?: string; expiresAt: string; expired: boolean; reason?: string;
  createdAt: string;
}
export interface AdminVerification {
  id: number; userId: number; fullName: string; username: string; email?: string; otp: string; linkedinUrl: string; companyName?: string;
  roleTitle?: string; expiresAt: string; expired: boolean; createdAt: string; newCompany?: boolean; }

export interface CreateOpportunity {
  title: string; jobLink?: string;
  /** Profession: a specialization code; industry: defaults to the company's; skills: up to 15. */
  specialization: string; industry?: string; skills?: string[];
  seniority?: string; location?: string;
  description?: string; price?: number; capacity: number; capacityMode?: CapacityMode;
  /** Not publicly advertised: the job link becomes optional. */
  internal?: boolean; employmentType?: EmploymentType; workMode?: WorkMode; applicationDeadline?: string;
}
export type EmploymentType = 'FULL_TIME' | 'PART_TIME' | 'CONTRACT' | 'INTERNSHIP';
export type WorkMode = 'ONSITE' | 'HYBRID' | 'REMOTE';
export interface Opportunity {
  id: number; companyId: number; companyName: string; title: string; jobLink?: string;
  field?: Label; specialization?: Label; industry?: Label; skills: string[];
  seniority?: string; location?: string; description?: string;
  internal: boolean; employmentType?: EmploymentType; workMode?: WorkMode; applicationDeadline?: string; deadlinePassed: boolean;
  status: 'OPEN' | 'CLOSED' | 'DELETED'; openOffers: number; createdAt: string;
}
export interface Page<T> { content: T[]; totalElements: number; totalPages: number; number: number; size: number; }
/** TOTAL: stop after N candidates; AT_A_TIME: N in progress at most, a referral frees a spot. */
export type CapacityMode = 'TOTAL' | 'AT_A_TIME';
export interface OfferCard {
  offerId: number; price: number; capacity: number; remainingCapacity: number; status: OfferStatus; referrer: PublicReferrer;
  capacityMode: CapacityMode;
}
export interface MyOffer {
  offerId: number; opportunity: Opportunity; price: number; capacity: number;
  /** What counts against the limit: accepted so far (TOTAL), or in progress now (AT_A_TIME). */
  acceptedCount: number; capacityMode: CapacityMode;
  status: OfferStatus; createdAt: string;
  /** Colleagues still taking requests on the same post: it stays if you withdraw. */
  othersReferring: number; }

export interface CreateRequest { offerId: number; cvId?: number; linkedinUrl?: string; message?: string; }
export interface RequestView {
  id: number; status: RequestStatus; disputed: boolean;
  opportunity: { id: number; title: string; companyName: string; specialization?: string; seniority?: string; location?: string; jobLink?: string };
  offerId: number; price: number; payoutMode?: PayoutMode; message?: string; rejectionReason?: RejectionReason;
  expiresAt?: string; /** the referrer reported an interview; waiting for the job seeker to confirm it */ awaitingInterviewConfirm?: boolean; createdAt: string; updatedAt: string;
  /** When the referrer wrote first in the chat; the job seeker can reply from then on. */
  chatStartedAt?: string;
  /** a completed request's chat stays open until then (to prepare for the interview) */
  chatOpenUntil?: string;
  /** for the referrer: ask now "Still planning to refer?" / "Any news from HR?" */
  askToExtend?: boolean;
  referrer: PublicReferrer; candidate?: { fullName: string; photoFileId?: number; linkedinUrl: string; cvLabel?: string; cvUrl?: string };
  /** Your side on this request: the job seeker who asked, or the referrer who received it. */
  viewerSide: ActorType;
}
export interface HistoryEntry {
  fromStatus?: RequestStatus; toStatus: RequestStatus; actorType: ActorType; reasonCode?: string; reasonText?: string; createdAt: string;
}

export interface AppNotification { id: number; type: string; payloadJson: string; readAt?: string; createdAt: string; }

// ---- phases 5-7 ----

export interface ChatMessage {
  id: number; requestId: number; senderRole: ActorType; mine: boolean; body?: string; attachmentFileId?: number; createdAt: string;
  editedAt?: string; deleted?: boolean;
  /** Your own message has been read by the other party. */
  seen?: boolean;
  /** Admins only: the text as first sent, when it was later edited or deleted. */
  originalBody?: string;
}
/** One row of the chat inbox. */
export interface ChatSummary { request: RequestView; lastMessage?: ChatMessage; unread: number; writable: boolean; side: ActorType; }
export interface ReadReceipt { requestId: number; lastReadId: number; }
export interface TypingSignal { requestId: number; role: ActorType; }
export type ProofType = 'REFERRAL' | 'INTERVIEW' | 'PAYMENT' | 'COMMISSION';
export interface Proof { id: number; type: ProofType; uploadedByRole: ActorType; mine: boolean; fileId: number; createdAt: string; }

export type PaymentStatus = 'DUE' | 'MARKED_PAID' | 'CONFIRMED' | 'PAYOUT_SENT';
export interface Payment {
  id: number; requestId: number; mode: PayoutMode; status: PaymentStatus; amount: number;
  commissionPct?: number; commissionAmount?: number; referrerNet?: number;
  instructions?: PaymentInstructions;
  payoutReference?: string; dueAt: string; paidMarkedAt?: string; confirmedAt?: string; payoutAt?: string;
}
export type CommissionStatus = 'PENDING' | 'PROOF_UPLOADED' | 'PROOF_REJECTED' | 'CONFIRMED';
/** Where to send money by InstaPay. No payTo: the account isn't set up yet. payLink: InstaPay's pay link (ipn.eg). */
export interface PaymentInstructions { method: string; payTo?: string; payToName?: string; checkoutUrl?: string; payLink?: string }

export interface Commission {
  id: number; paymentId: number; requestId: number; amount: number; status: CommissionStatus; dueAt: string;
  overdue: boolean; proofFileId?: number; createdAt: string;
  /** why the admin didn't accept the proof (PROOF_REJECTED only) */
  rejectReason?: string;
  /** our InstaPay, while it is still to pay */
  instructions?: PaymentInstructions;
}

export type ReportReason = 'DID_NOT_PAY' | 'DID_NOT_REFER' | 'FAKE_PROFILE' | 'ABUSE' | 'OTHER' | 'INTERVIEW_DISPUTE';
export type FeedbackKind = 'PROBLEM' | 'SUGGESTION' | 'OTHER';
export type FeedbackStatus = 'OPEN' | 'DONE';
export interface Feedback {
  id: number; kind: FeedbackKind; message: string; screenshotFileId?: number; platform?: string; status: FeedbackStatus;
  reply?: string; createdAt: string; closedAt?: string;
}
/** The admin list: the message and who sent it. */
export interface AdminFeedback { feedback: Feedback; userId: number; username?: string; email?: string; }
export type ReportStatus = 'OPEN' | 'DISMISSED' | 'ACTION_TAKEN';
export type ReportAction = 'DISMISS' | 'BLOCK_REPORTED' | 'BLOCK_REPORTER' | 'CONFIRM_INTERVIEW' | 'CLOSE_WITHOUT_PAYMENT';
export interface Report {
  id: number; requestId: number; reporterRole: ActorType; reason: ReportReason; description?: string; status: ReportStatus;
  resolution?: string; attachmentFileIds: number[]; createdAt: string; resolvedAt?: string;
}
export interface ReportCase {
  report: Report; reporterId: number; reportedId: number; request: RequestView; history: HistoryEntry[];
  chat: ChatMessage[]; proofs: Proof[];
}

export interface AdminUser {
  id: number; role: Role; roles?: Role[]; fullName?: string; username: string; /** only for Google accounts */ email?: string; linkedinUrl?: string;
  candidateName?: string; candidatePhotoFileId?: number; referrerName?: string; referrerPhotoFileId?: number;
  nickname?: string; nickPhotoFileId?: number;
  approvalStatus: Approval; approvalReason?: AccountRejectReason; approvalNote?: string; approvalDecidedAt?: string;
  status: 'ACTIVE' | 'BLOCKED'; createdAt: string; blockedAt?: string; blockedReason?: string; companyName?: string;
  roleTitle?: string; verificationStatus?: VerificationStatus; displayMode?: DisplayMode; referrerStats?: ReferrerStats;
  /** The two sign-up steps. */
  emailVerified?: boolean; linkedinStatus?: LinkedinStatus;
}
export interface AdminStats {
  users: Record<string, Record<string, number>>; opportunities: Record<string, number>; requests: Record<string, number>;
  gmv: number; revenueCollected: number; commissionOutstanding: number; openReports: number; openFeedback: number; pendingVerifications: number;
  /** the to-do list: each is a queue on one admin page */
  accountsToReview: number; paymentsToConfirm: number; payoutsToSend: number; proofsToCheck: number;
}

/** A pending "add admin": the email becomes an admin on its next Google sign-in. */
export interface AdminInvite { id: number; email: string; invitedById: number; invitedBy?: string; createdAt: string; }

export interface BlacklistEntry { id: number; email?: string; linkedinUrl?: string; reason?: string; userId?: number; createdAt: string; }

/** After withdrawing or finishing an offer: was the post removed (nobody left), or does it stay with colleagues? */
export interface WithdrawResult { postRemoved: boolean; othersReferring: number; handedOver: boolean; }
