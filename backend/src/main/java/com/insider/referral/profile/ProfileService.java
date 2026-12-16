package com.insider.referral.profile;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.List;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;
import com.insider.referral.company.CompanyRepository;
import com.insider.referral.file.FileService;
import com.insider.referral.file.StoredFile;
import com.insider.referral.profile.ProfileDtos.*;
import com.insider.referral.request.PointsService;
import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;

@Service
public class ProfileService {
    private static final BigDecimal HUNDRED = BigDecimal.valueOf(100);

    private final CandidateProfileRepository candidates;
    private final CandidateInterestRepository interests;
    private final ReferrerProfileRepository referrers;
    private final CompanyRepository companies;
    private final FileService files;
    private final PointsService points;
    private final ReferrerPresenter presenter;
    private final SettingsService settings;

    /** Enough for "Backend", "AI", "Data" and a couple more; keeps the request picker short. */
    static final int MAX_CVS = 5;

    private final CandidateCvRepository cvs;
    private final java.time.Clock clock;

    private final com.insider.referral.taxonomy.TaxonomyService taxonomy;

    private static String code(com.insider.referral.taxonomy.TaxonomyService.Label l) { return l == null ? null : l.code(); }

    public ProfileService(CandidateProfileRepository candidates, CandidateInterestRepository interests,
                          ReferrerProfileRepository referrers, CompanyRepository companies, FileService files,
                          PointsService points, ReferrerPresenter presenter, SettingsService settings,
                          CandidateCvRepository cvs, java.time.Clock clock,
                          com.insider.referral.taxonomy.TaxonomyService taxonomy) {
        this.taxonomy = taxonomy;
        this.cvs = cvs;
        this.clock = clock;
        this.candidates = candidates;
        this.interests = interests;
        this.referrers = referrers;
        this.companies = companies;
        this.files = files;
        this.points = points;
        this.presenter = presenter;
        this.settings = settings;
    }

    // ---- candidate ----

    @Transactional
    public CandidateProfileDto candidate(Long userId) {
        int balance = points.balance(userId).balance();
        CandidateProfile p = candidates.findById(userId).orElseThrow(() -> ApiException.notFound("Candidate profile"));
        return new CandidateProfileDto(p.getUserId(), p.getFullName(), p.getPhotoFileId(), balance, cvs(userId));
    }

    @Transactional
    public CandidateProfileDto updateCandidate(Long userId, UpdateCandidateProfile body) {
        CandidateProfile p = candidates.findById(userId).orElseThrow(() -> ApiException.notFound("Candidate profile"));
        if (body.fullName() != null) p.setFullName(body.fullName().trim());
        if (body.photoFileId() != null) {
            files.requireOwned(body.photoFileId(), userId, StoredFile.Purpose.PHOTO);
            p.setPhotoFileId(body.photoFileId());
            // one real photo per person: it is also the photo shown when they refer (unless they appear anonymously)
            referrers.findById(userId).ifPresent(r -> r.setPhotoFileId(body.photoFileId()));
        }
        return candidate(userId);
    }

    // ---- CV links ----

    public List<CvDto> cvs(Long userId) {
        return cvs.findByUserIdOrderByIdAsc(userId).stream().map(ProfileService::toDto).toList();
    }

    @Transactional
    public CvDto addCv(Long userId, SaveCv body) {
        if (cvs.countByUserId(userId) >= MAX_CVS) {
            throw ApiException.conflict("CV_LIMIT", "You can keep up to " + MAX_CVS + " CV links");
        }
        CandidateCv cv = new CandidateCv();
        cv.setUserId(userId);
        cv.setLabel(body.label().trim());
        cv.setUrl(cvUrl(body.url()));
        cv.setCreatedAt(java.time.Instant.now(clock));
        return toDto(cvs.save(cv));
    }

    @Transactional
    public CvDto updateCv(Long userId, Long cvId, SaveCv body) {
        CandidateCv cv = cvs.findByIdAndUserId(cvId, userId).orElseThrow(() -> ApiException.notFound("CV"));
        cv.setLabel(body.label().trim());
        cv.setUrl(cvUrl(body.url()));
        return toDto(cv);
    }

    /** Requests already sent keep the name and link they were sent with. */
    @Transactional
    public void deleteCv(Long userId, Long cvId) {
        CandidateCv cv = cvs.findByIdAndUserId(cvId, userId).orElseThrow(() -> ApiException.notFound("CV"));
        cvs.delete(cv);
    }

    /** A full https link (Google Drive, OneDrive, Dropbox, a personal site…). Anything else is refused. */
    static String cvUrl(String raw) {
        String url = raw == null ? "" : raw.trim();
        if (!url.matches("(?i)^https://[a-z0-9.-]+\\.[a-z]{2,}(?::\\d+)?(?:[/?#]\\S*)?$")) {
            throw ApiException.badRequest("INVALID_CV_URL", "Use a full https:// link, for example a Google Drive share link");
        }
        return url;
    }

    private static CvDto toDto(CandidateCv cv) {
        return new CvDto(cv.getId(), cv.getLabel(), cv.getUrl(), cv.getCreatedAt());
    }

    public List<InterestDto> interests(Long userId) {
        return interests.findByUserId(userId).stream()
                .map(i -> new InterestDto(code(taxonomy.field(i.getFieldId())), code(taxonomy.specialization(i.getSpecializationId())),
                        code(taxonomy.industry(i.getIndustryId())), i.getCompanyId(), i.getSeniority(), i.getLocation(), i.getKeyword()))
                .toList();
    }

    @Transactional
    public List<InterestDto> replaceInterests(Long userId, List<InterestDto> list) {
        interests.deleteByUserId(userId);
        for (InterestDto d : list) {
            String keyword = d.keyword() == null || d.keyword().isBlank() ? null : d.keyword().trim().replaceAll("\\s+", " ");
            if (keyword != null && !keyword.matches("[\\p{L}\\p{N}][\\p{L}\\p{N} .+#/-]{0,39}")) {
                throw ApiException.badRequest("INVALID_KEYWORD", "Use letters, numbers and . + # / - only");
            }
            Long specId = taxonomy.specializationId(d.specialization());
            Long fieldId = specId != null ? taxonomy.fieldOfSpecialization(specId) : taxonomy.fieldId(d.field());
            if (specId != null && d.field() != null && !d.field().isBlank() && !fieldId.equals(taxonomy.fieldId(d.field()))) {
                throw ApiException.badRequest("INVALID_SPECIALIZATION", "That specialization belongs to another field");
            }
            Long industryId = taxonomy.industryId(d.industry());
            if (fieldId == null && industryId == null && d.companyId() == null && keyword == null) {
                throw ApiException.badRequest("INTEREST_EMPTY", "Each alert needs a profession, an industry, a company or a keyword");
            }
            if (d.companyId() != null && !companies.existsById(d.companyId())) throw ApiException.notFound("Company");
            CandidateInterest i = new CandidateInterest();
            i.setUserId(userId);
            i.setFieldId(fieldId);
            i.setSpecializationId(specId);
            i.setIndustryId(industryId);
            i.setCompanyId(d.companyId());
            i.setSeniority(d.seniority());
            i.setLocation(d.location());
            i.setKeyword(keyword);
            interests.save(i);
        }
        return interests(userId);
    }

    // ---- referrer ----

    public ReferrerProfileDto referrer(Long userId) {
        ReferrerProfile p = referrers.findById(userId).orElseThrow(() -> ApiException.notFound("Referrer profile"));
        String company = p.getCompanyId() == null ? null
                : companies.findById(p.getCompanyId()).map(c -> c.getName()).orElse(null);
        return new ReferrerProfileDto(p.getUserId(), p.getFullName(), p.getPhotoFileId(), p.getNickname(), p.getNickPhotoFileId(),
                p.getCompanyId(), company,
                p.getRoleTitle(), p.getDisplayMode(), p.getVerificationStatus(), p.getPayoutMode(),
                p.getInstapayNumber(), p.getInstapayName(), p.isShowRoleTitle(), presenter.stats(userId));
    }

    /** Sign-up: the referrer appears anonymously from the start, under a nickname they chose. */
    @Transactional
    public void startAnonymous(Long userId, String nickname) {
        ReferrerProfile p = referrers.findById(userId).orElseThrow(() -> ApiException.notFound("Referrer profile"));
        String nick = nickname == null ? null : cleanNickname(nickname, userId);
        if (nick == null) throw ApiException.badRequest("NICKNAME_REQUIRED", "Pick a nickname to appear anonymously");
        p.setNickname(nick);
        p.setDisplayMode(ReferrerProfile.DisplayMode.ANONYMOUS);
    }

    /** Trimmed, valid and unused nickname, or null when empty. */
    private String cleanNickname(String raw, Long userId) {
        String nick = raw.trim().replaceAll("\\s+", " ");
        if (nick.isEmpty()) return null;
        if (!nick.matches("[\\p{L}\\p{N}][\\p{L}\\p{N} '-]{1,38}[\\p{L}\\p{N}]")) {
            throw ApiException.badRequest("INVALID_NICKNAME", "Use 3-40 letters, numbers and spaces");
        }
        if (referrers.existsByNicknameIgnoreCaseAndUserIdNot(nick, userId)) {
            throw ApiException.conflict("NICKNAME_TAKEN", "Someone already uses this nickname");
        }
        // a nickname must not give away who the referrer is ...
        if (looksLikeOwnName(nick, userId)) {
            throw ApiException.badRequest("NICKNAME_IS_YOUR_NAME", "Your nickname can't be your real name");
        }
        // ... nor pass as someone else (the message doesn't say why, so it reveals nobody's account)
        if (referrers.existsByFullNameIgnoreCaseAndUserIdNot(nick, userId)
                || candidates.existsByFullNameIgnoreCaseAndUserIdNot(nick, userId)) {
            throw ApiException.conflict("NICKNAME_NOT_ALLOWED", "Choose a different nickname");
        }
        return nick;
    }

    /** True when the nickname holds the person's whole real name, or is made only of parts of it ("Omar", "Test Omar"). */
    private boolean looksLikeOwnName(String nick, Long userId) {
        java.util.Set<String> nickWords = nameWords(nick);
        if (nickWords.isEmpty()) return false;
        java.util.List<String> realNames = new java.util.ArrayList<>();
        referrers.findById(userId).map(ReferrerProfile::getFullName).ifPresent(realNames::add);
        candidates.findById(userId).map(CandidateProfile::getFullName).ifPresent(realNames::add);
        for (String real : realNames) {
            java.util.Set<String> realWords = nameWords(real);
            if (realWords.isEmpty()) continue;
            if (nickWords.containsAll(realWords) || realWords.containsAll(nickWords)) return true;
        }
        return false;
    }

    private static java.util.Set<String> nameWords(String name) {
        if (name == null) return java.util.Set.of();
        java.util.Set<String> out = new java.util.HashSet<>();
        for (String w : name.toLowerCase(java.util.Locale.ROOT).split("[^\\p{L}\\p{N}]+")) {
            if (!w.isEmpty()) out.add(w);
        }
        return out;
    }

    /** Company and role change only through re-verification (VerificationService). */
    @Transactional
    public ReferrerProfileDto updateReferrer(Long userId, UpdateReferrerProfile body) {
        ReferrerProfile p = referrers.findById(userId).orElseThrow(() -> ApiException.notFound("Referrer profile"));
        if (body.fullName() != null) p.setFullName(body.fullName().trim());
        if (body.photoFileId() != null) {
            files.requireOwned(body.photoFileId(), userId, StoredFile.Purpose.PHOTO);
            p.setPhotoFileId(body.photoFileId());
            // the same real photo on the job-seeker side
            candidates.findById(userId).ifPresent(c -> c.setPhotoFileId(body.photoFileId()));
        }
        if (body.nickname() != null) p.setNickname(cleanNickname(body.nickname(), userId));
        if (body.nickPhotoFileId() != null) {
            files.requireOwned(body.nickPhotoFileId(), userId, StoredFile.Purpose.PHOTO);
            p.setNickPhotoFileId(body.nickPhotoFileId());
        }
        if (body.displayMode() != null) p.setDisplayMode(body.displayMode());
        if (body.showRoleTitle() != null) p.setShowRoleTitle(body.showRoleTitle());
        if (p.getDisplayMode() == ReferrerProfile.DisplayMode.ANONYMOUS && p.getNickname() == null) {
            throw ApiException.badRequest("NICKNAME_REQUIRED", "Pick a nickname to appear anonymously");
        }
        // Payout details are checked only when this save is about payout: a new photo, name or privacy choice must
        // not fail because the InstaPay details aren't filled in yet.
        boolean payoutTouched = (body.payoutMode() != null && body.payoutMode() != p.getPayoutMode())
                || body.instapayNumber() != null || body.instapayName() != null;
        if (body.instapayNumber() != null) p.setInstapayNumber(body.instapayNumber());
        if (body.instapayName() != null) p.setInstapayName(InstapayName.normalize(body.instapayName()));
        // Payout mode change applies to future requests only: it is locked per request at ACCEPTED.
        if (body.payoutMode() != null) p.setPayoutMode(body.payoutMode());
        if (!payoutTouched) return referrer(userId);
        if (p.getPayoutMode() == ReferrerProfile.PayoutMode.DIRECT && (p.getInstapayNumber() == null || p.getInstapayNumber().isBlank())) {
            throw ApiException.badRequest("INSTAPAY_REQUIRED", "Direct payout needs an InstaPay number");
        }
        // "paid through ProLink" needs our own InstaPay account, or job seekers would have no one to pay
        if (body.payoutMode() == ReferrerProfile.PayoutMode.PLATFORM && settings.get(SettingKey.PLATFORM_INSTAPAY).isBlank()) {
            throw ApiException.conflict("PLATFORM_PAYOUT_UNAVAILABLE", "Payment through ProLink isn't available right now. Choose direct payment.");
        }
        if (p.getPayoutMode() == ReferrerProfile.PayoutMode.DIRECT && p.getInstapayName() == null) {
            throw ApiException.badRequest("INSTAPAY_NAME_REQUIRED", "Add your name as InstaPay shows it, e.g. AHMED R**** J****");
        }
        return referrer(userId);
    }

    private static final String[] NICK_ADJ = {"Ginger", "Blue", "Quiet", "Brave", "Clever", "Sunny", "Silver", "Swift", "Calm",
            "Golden", "Lucky", "Misty", "Bold", "Gentle", "Happy", "Mighty", "Witty", "Cosmic", "Velvet", "Amber", "Crimson",
            "Jade", "Frosty", "Noble", "Rusty", "Shy", "Sly", "Tiny", "Wise", "Zesty"};
    private static final String[] NICK_ANIMAL = {"Cat", "Elephant", "Fox", "Owl", "Panda", "Falcon", "Otter", "Tiger", "Koala",
            "Dolphin", "Lynx", "Raven", "Camel", "Hawk", "Turtle", "Wolf", "Bear", "Penguin", "Gazelle", "Heron", "Ibis",
            "Lion", "Lemur", "Badger", "Squirrel", "Hedgehog", "Peacock", "Jaguar", "Beaver", "Puffin"};

    /** A few nicknames nobody uses yet, like "Ginger Cat" or "Blue Elephant". */
    public List<String> nicknameSuggestions() {
        java.util.concurrent.ThreadLocalRandom rnd = java.util.concurrent.ThreadLocalRandom.current();
        java.util.LinkedHashSet<String> out = new java.util.LinkedHashSet<>();
        for (int tries = 0; out.size() < 6 && tries < 60; tries++) {
            String nick = NICK_ADJ[rnd.nextInt(NICK_ADJ.length)] + " " + NICK_ANIMAL[rnd.nextInt(NICK_ANIMAL.length)];
            if (!referrers.existsByNicknameIgnoreCase(nick)) out.add(nick);
        }
        return List.copyOf(out);
    }

    /** Spec 8: show the referrer the net amount before they choose the payout mode. */
    public PayoutPreview payoutPreview(BigDecimal price) {
        BigDecimal p = price == null ? settings.getDecimal(SettingKey.DEFAULT_OFFER_PRICE) : price;
        BigDecimal direct = settings.getDecimal(SettingKey.COMMISSION_DIRECT_PCT);
        BigDecimal platform = settings.getDecimal(SettingKey.COMMISSION_PLATFORM_PCT);
        BigDecimal max = settings.getDecimal(SettingKey.MAX_OFFER_PRICE);
        return new PayoutPreview(p, direct, net(p, direct), platform, net(p, platform), max);
    }

    public static BigDecimal net(BigDecimal price, BigDecimal pct) {
        return price.subtract(price.multiply(pct).divide(HUNDRED, 2, RoundingMode.HALF_UP)).setScale(2, RoundingMode.HALF_UP);
    }
}
