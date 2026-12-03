package com.insider.referral.profile;

import java.math.BigDecimal;
import java.util.List;

import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import com.insider.referral.profile.ProfileDtos.*;
import com.insider.referral.request.PointsService;
import com.insider.referral.security.AuthPrincipal;

import jakarta.validation.Valid;

@RestController
@RequestMapping("/api/v1")
public class ProfileController {
    private final ProfileService profiles;
    private final PointsService points;

    public ProfileController(ProfileService profiles, PointsService points) {
        this.profiles = profiles;
        this.points = points;
    }

    @GetMapping("/candidate/profile")
    @PreAuthorize("hasRole('CANDIDATE')")
    public CandidateProfileDto candidate(@AuthenticationPrincipal AuthPrincipal me) {
        return profiles.candidate(me.id());
    }

    @PutMapping("/candidate/profile")
    @PreAuthorize("hasRole('CANDIDATE')")
    public CandidateProfileDto updateCandidate(@AuthenticationPrincipal AuthPrincipal me, @Valid @RequestBody UpdateCandidateProfile body) {
        return profiles.updateCandidate(me.id(), body);
    }

    @GetMapping("/candidate/cvs")
    @PreAuthorize("hasRole('CANDIDATE')")
    public List<CvDto> cvs(@AuthenticationPrincipal AuthPrincipal me) {
        return profiles.cvs(me.id());
    }

    @PostMapping("/candidate/cvs")
    @PreAuthorize("hasRole('CANDIDATE')")
    @ResponseStatus(HttpStatus.CREATED)
    public CvDto addCv(@AuthenticationPrincipal AuthPrincipal me, @Valid @RequestBody SaveCv body) {
        return profiles.addCv(me.id(), body);
    }

    @PutMapping("/candidate/cvs/{id}")
    @PreAuthorize("hasRole('CANDIDATE')")
    public CvDto updateCv(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @Valid @RequestBody SaveCv body) {
        return profiles.updateCv(me.id(), id, body);
    }

    @DeleteMapping("/candidate/cvs/{id}")
    @PreAuthorize("hasRole('CANDIDATE')")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void deleteCv(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        profiles.deleteCv(me.id(), id);
    }

    @GetMapping("/candidate/interests")
    @PreAuthorize("hasRole('CANDIDATE')")
    public List<InterestDto> interests(@AuthenticationPrincipal AuthPrincipal me) {
        return profiles.interests(me.id());
    }

    @PutMapping("/candidate/interests")
    @PreAuthorize("hasRole('CANDIDATE')")
    public List<InterestDto> replaceInterests(@AuthenticationPrincipal AuthPrincipal me, @Valid @RequestBody ReplaceInterests body) {
        return profiles.replaceInterests(me.id(), body.interests());
    }

    @GetMapping("/candidate/points")
    @PreAuthorize("hasRole('CANDIDATE')")
    public PointsService.PointsBalance points(@AuthenticationPrincipal AuthPrincipal me) {
        return points.balance(me.id());
    }

    /** Public: the sign-up page offers these before the account exists (random unused names, nothing personal). */
    @GetMapping("/referrer/nickname-suggestions")
    public List<String> nicknameSuggestions() {
        return profiles.nicknameSuggestions();
    }

    @GetMapping("/referrer/profile")
    @PreAuthorize("hasRole('REFERRER')")
    public ReferrerProfileDto referrer(@AuthenticationPrincipal AuthPrincipal me) {
        return profiles.referrer(me.id());
    }

    @PutMapping("/referrer/profile")
    @PreAuthorize("hasRole('REFERRER')")
    public ReferrerProfileDto updateReferrer(@AuthenticationPrincipal AuthPrincipal me, @Valid @RequestBody UpdateReferrerProfile body) {
        return profiles.updateReferrer(me.id(), body);
    }

    @GetMapping("/referrer/payout-preview")
    @PreAuthorize("hasRole('REFERRER')")
    public PayoutPreview payoutPreview(@RequestParam(required = false) BigDecimal price) {
        return profiles.payoutPreview(price);
    }
}
