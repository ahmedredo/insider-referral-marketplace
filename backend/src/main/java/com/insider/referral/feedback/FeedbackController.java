package com.insider.referral.feedback;

import java.util.List;

import org.springframework.http.HttpStatus;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import com.insider.referral.feedback.FeedbackService.*;
import com.insider.referral.security.AuthPrincipal;

@RestController
@RequestMapping("/api/v1")
public class FeedbackController {
    private final FeedbackService feedback;

    public FeedbackController(FeedbackService feedback) { this.feedback = feedback; }

    /** Anyone signed in: a problem or a suggestion from the app's settings. */
    @PostMapping("/feedback")
    @ResponseStatus(HttpStatus.CREATED)
    public FeedbackDto send(@AuthenticationPrincipal AuthPrincipal me, @RequestBody SendFeedback body) {
        return feedback.send(me.id(), body);
    }

    /** What I sent, with the replies. */
    @GetMapping("/feedback/mine")
    public List<FeedbackDto> mine(@AuthenticationPrincipal AuthPrincipal me) {
        return feedback.mine(me.id());
    }

    /** I opened my messages: the replies aren't new any more. */
    @PostMapping("/feedback/mine/seen")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void seen(@AuthenticationPrincipal AuthPrincipal me) {
        feedback.markRepliesSeen(me.id());
    }

    @GetMapping("/admin/feedback")
    public List<AdminFeedbackDto> list(@RequestParam(defaultValue = "OPEN") Feedback.Status status,
                                       @RequestParam(defaultValue = "0") int page, @RequestParam(defaultValue = "50") int size) {
        return feedback.list(status, page, size);
    }

    @PostMapping("/admin/feedback/{id}/reply")
    public FeedbackDto reply(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @RequestBody Reply body) {
        return feedback.reply(me.id(), id, body);
    }

    @PostMapping("/admin/feedback/{id}/done")
    public FeedbackDto done(@PathVariable Long id) {
        return feedback.markDone(id);
    }
}
