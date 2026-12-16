import { Component, ElementRef, OnInit, ViewChild, computed, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { Observable } from 'rxjs';
import { Api } from '../../core/api.service';
import { HistoryEntry, RejectionReason, ReportReason, RequestStatus, RequestView } from '../../core/api.models';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { ReferrerNamePipe, StatusBadgeComponent, Toast, TrackRecordComponent, SkeletonComponent } from '../../shared/shared';
import { ChatPanelComponent } from './chat-panel.component';
import { PaymentPanelComponent } from './payment-panel.component';
import { ProofsPanelComponent } from './proofs-panel.component';

/** Chat opens when the referrer opens the request to review it. */
const CHAT_WRITABLE: RequestStatus[] = ['UNDER_REVIEW', 'ACCEPTED', 'REFERRED', 'INTERVIEW_SCHEDULED', 'PAID'];
const PAYMENT_STAGE: RequestStatus[] = ['INTERVIEW_SCHEDULED', 'PAID', 'COMPLETED'];

import { AvatarComponent } from '../../shared/avatar.component';
@Component({
  selector: 'app-request-detail',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe, StatusBadgeComponent, TrackRecordComponent, ReferrerNamePipe,
    ChatPanelComponent, PaymentPanelComponent, ProofsPanelComponent, SkeletonComponent, AvatarComponent],
  styles: [`
    .layout { display: grid; gap: 1rem; grid-template-columns: minmax(0, 1fr) minmax(0, 1fr); align-items: start; }
    @media (max-width: 820px) { .layout { grid-template-columns: 1fr; } }
  `],
  template: `
    <main class="container stack">
      @if (req(); as r) {
        <div class="row spread">
          <div>
            <a [routerLink]="['/opportunities', r.opportunity.id]" class="muted small">{{ r.opportunity.companyName }}</a>
            <h1>{{ r.opportunity.title }}</h1>
          </div>
          <div class="row">
            @if (r.disputed) { <span class="badge" data-tone="bad">{{ 'req.disputed' | t }}</span> }
            <app-status [status]="r.status" />
          </div>
        </div>

        @if (closedReason(); as reason) { <div class="notice">{{ reason }}</div> }
        @if (r.status === 'REJECTED' && r.rejectionReason) {
          <div class="notice bad stack" style="gap:.35rem">
            <strong>{{ 'req.rejectedBecause' | t }} {{ 'reason.' + r.rejectionReason | t }}</strong>
            @if (rejectFeedback()) {
              <div>
                <div class="small" style="font-weight:600;opacity:.85">{{ 'req.feedbackFrom' | t }}</div>
                <p class="user-text" style="white-space:pre-line;margin:0;color:var(--text)">“{{ rejectFeedback() }}”</p>
              </div>
            }
          </div>
        }
        @if (isReferrer && r.askToExtend) {
          <!-- only the referrer answers; saying yes gives the request more time, it isn't a status -->
          <div class="notice warn stack" role="alert" style="gap:.6rem">
            <div>
              <strong style="display:block">{{ (r.status === 'ACCEPTED' ? 'req.ask.acceptedTitle' : 'req.ask.referredTitle') | t }}</strong>
              <span class="small">{{ (r.status === 'ACCEPTED' ? 'req.ask.acceptedText' : 'req.ask.referredText') | t: { t: i18n.date(r.expiresAt!) } }}</span>
            </div>
            <div class="row">
              <button (click)="run(api.extendRequest(r.id))" [disabled]="busy()">{{ (r.status === 'ACCEPTED' ? 'req.ask.acceptedYes' : 'req.ask.referredYes') | t }}</button>
              @if (r.status === 'ACCEPTED') {
                <button class="secondary" (click)="cannotRefer()" [disabled]="busy()">{{ 'req.ask.cannotRefer' | t }}</button>
              }
            </div>
          </div>
        }
        @if (r.awaitingInterviewConfirm) {
          @if (isCandidate) {
            <div class="notice warn stack" role="alert" style="gap:.6rem">
              <div>
                <strong style="display:block">{{ 'req.confirmInterviewTitle' | t }}</strong>
                <span class="small">{{ (r.price === 0 ? 'req.confirmInterviewTextFree' : 'req.confirmInterviewText') | t }}</span>
              </div>
              <div class="row">
                <button (click)="run(api.confirmInterview(r.id))" [disabled]="busy()">{{ 'req.confirmInterview' | t }}</button>
                <button class="secondary" (click)="disputeDlg.showModal()" [disabled]="busy()">{{ 'req.disputeInterview' | t }}</button>
              </div>
            </div>
          } @else {
            <div class="notice">{{ 'req.waitingCandidateConfirm' | t }}</div>
          }
        }

        <div class="layout">
          <div class="stack">
            <section class="card stack">
              @if (isCandidate) {
                <strong>{{ r.referrer | refName }}</strong>
                <span class="muted small">@if (r.referrer.roleTitle) { {{ r.referrer.roleTitle }} · }{{ r.referrer.companyName }}</span>
                <app-track [stats]="r.referrer.stats" />
              } @else if (r.candidate) {
                <div class="row" style="gap:.75rem">
                  <app-avatar [fileId]="r.candidate.photoFileId" [size]="52" [fallback]="(r.candidate.fullName || '?').charAt(0)" [alt]="r.candidate.fullName" />
                  <h3 style="margin:0">{{ 'req.candidate' | t }}: {{ r.candidate.fullName }}</h3>
                </div>
                <div class="row">
                  @if (r.candidate.cvUrl) {
                    <a class="btn" [href]="r.candidate.cvUrl" target="_blank" rel="noopener noreferrer" [title]="r.candidate.cvUrl">
                      📄 {{ 'req.openCvNamed' | t: { name: r.candidate.cvLabel ?? '' } }} ↗</a>
                  }
                  <a class="btn secondary" [href]="r.candidate.linkedinUrl" target="_blank" rel="noopener">{{ 'req.linkedin' | t }} ↗</a>
                </div>
              }
              <div class="row spread small"><span class="muted">{{ 'req.price' | t }}</span><strong>{{ i18n.price(r.price) }}</strong></div>
              @if (r.payoutMode) { <span class="muted small">{{ 'req.payoutLocked' | t: { mode: ('payout.' + r.payoutMode | t) } }}</span> }
              @if (r.expiresAt) { <span class="muted small">{{ 'req.expires' | t: { t: i18n.date(r.expiresAt) } }}</span> }
              @if (r.message) {
                <div><div class="muted small">{{ 'req.message' | t }}</div><p class="user-text" style="white-space:pre-line">{{ r.message }}</p></div>
              }
            </section>

            <div class="row">
              @if (isReferrer) {
                @if (r.status === 'REQUESTED' || r.status === 'UNDER_REVIEW') {
                  <button (click)="run(api.accept(r.id))" [disabled]="busy()">{{ 'req.accept' | t }}</button>
                  <button class="danger" (click)="rejectDlg.showModal()" [disabled]="busy()">{{ 'req.reject' | t }}</button>
                }
                @if (r.status === 'ACCEPTED') {
                  <button (click)="referredDlg.showModal()" [disabled]="busy()">{{ 'req.sentToHr' | t }}</button>
                }
                @if (r.status === 'REFERRED') {
                  <button (click)="run(api.markInterview(r.id))" [disabled]="busy()">{{ 'req.markInterview' | t }}</button>
                }
              }
              @if (isCandidate && r.status === 'REFERRED') {
                <button (click)="run(api.markInterview(r.id))" [disabled]="busy()">{{ (r.price === 0 ? 'req.iGotInterviewFree' : 'req.iGotInterview') | t }}</button>
                @if (r.price !== 0) { <span class="small muted">{{ 'req.iGotInterviewHint' | t }}</span> }
              }
              @if (wasAccepted() && !isAdmin) {
                <button class="secondary" (click)="reportDlg.showModal()">⚑ {{ 'report.button' | t }}</button>
              }
            </div>

            @if (showPayment()) {
              <app-payment-panel [requestId]="r.id" [role]="role!" (changed)="reload()" />
            }

            <section class="card stack">
              <h3>{{ 'req.timeline' | t }}</h3>
              <ol class="timeline">
                @for (h of history(); track $index) {
                  <li>
                    <strong>{{ 'status.' + h.toStatus | t }}</strong>
                    <div class="muted small">{{ i18n.date(h.createdAt) }} · {{ 'req.by' | t: { actor: ('actor.' + h.actorType | t) } }}</div>
                    @if (h.reasonCode && i18n.has('reason.' + h.reasonCode)) { <div class="small">{{ 'reason.' + h.reasonCode | t }}</div> }
                    @if (h.reasonText) { <div class="small user-text">{{ h.reasonText }}</div> }
                  </li>
                }
              </ol>
            </section>
          </div>

          <div class="stack">
            @if (r.status === 'REQUESTED') {
              <section class="card"><p class="muted small">{{ 'chat.opensOnReview' | t }}</p></section>
            } @else {
              <app-chat-panel [requestId]="r.id" [canWrite]="chatWritable() && !isAdmin"
                              [waitForReferrer]="r.viewerSide === 'CANDIDATE' && !r.chatStartedAt" />
            }
            @if (wasAccepted()) {
              <app-proofs-panel [requestId]="r.id" [status]="r.status" [canAdd]="!isAdmin" />
            }
          </div>
        </div>
      } @else {
        <app-skeleton />
      }

      <dialog #rejectDlg>
        <form class="stack" (ngSubmit)="reject()">
          <div>
            <h2>{{ 'req.rejectTitle' | t }}</h2>
            <p class="muted small" style="margin:0">{{ 'req.rejectIntro' | t }}</p>
          </div>
          <div class="stack" style="gap:.45rem" role="radiogroup" [attr.aria-label]="'req.rejectTitle' | t">
            @for (rr of reasons; track rr) {
              <label class="choice" [class.chosen]="rejectReason() === rr">
                <input type="radio" name="reason" [value]="rr" [(ngModel)]="rejectReason">
                <span><strong>{{ 'reason.' + rr | t }}</strong><span class="muted small" style="display:block;font-weight:400">{{ 'reasonHint.' + rr | t }}</span></span>
              </label>
            }
          </div>
          <label>{{ 'req.feedback' | t }}
            @if (!needsFeedback()) { <span class="muted small" style="font-weight:400">({{ 'common.optional' | t }})</span> }
            <textarea name="fb" [(ngModel)]="feedback" maxlength="2000" rows="4" [placeholder]="'req.feedbackPlaceholder' | t"></textarea>
            <span class="muted small" style="font-weight:400">{{ 'req.feedbackHint' | t }}</span>
          </label>
          <div class="row">
            <button type="submit" class="danger" [disabled]="needsFeedback() && !feedback.trim()">{{ 'req.reject' | t }}</button>
            <button type="button" class="secondary" (click)="rejectDlg.close()">{{ 'common.cancel' | t }}</button>
          </div>
        </form>
      </dialog>

      <dialog #referredDlg>
        <form class="stack" (ngSubmit)="markReferred()">
          <h2>{{ 'req.sentToHr' | t }}</h2>
          <p>{{ 'req.sentToHrText' | t }}</p>
          <div class="row">
            <button type="submit" [disabled]="busy()">{{ 'common.confirmBtn' | t }}</button>
            <button type="button" class="secondary" (click)="referredDlg.close()">{{ 'common.cancel' | t }}</button>
          </div>
        </form>
      </dialog>

      <dialog #disputeDlg>
        <form class="stack" (ngSubmit)="dispute()">
          <h2>{{ 'req.disputeInterview' | t }}</h2>
          <p class="muted small">{{ 'req.disputeText' | t }}</p>
          <textarea name="dd" [(ngModel)]="disputeText" maxlength="2000"></textarea>
          <div class="row">
            <button type="submit" class="danger" [disabled]="busy()">{{ 'common.submit' | t }}</button>
            <button type="button" class="secondary" (click)="disputeDlg.close()">{{ 'common.cancel' | t }}</button>
          </div>
        </form>
      </dialog>

      <dialog #reportDlg>
        <form class="stack" (ngSubmit)="report()">
          <h2>{{ 'report.title' | t }}</h2>
          <p class="muted small">{{ 'report.text' | t }}</p>
          <select name="rr" [(ngModel)]="reportReason">
            @for (x of reportReasons; track x) { <option [value]="x">{{ 'report.reason.' + x | t }}</option> }
          </select>
          <textarea name="rd" [(ngModel)]="reportText" maxlength="4000" [placeholder]="'report.describe' | t"></textarea>
          <label>{{ 'report.attachments' | t }} <span class="muted small">({{ 'common.optional' | t }})</span>
            <input type="file" multiple accept="image/png,image/jpeg,image/webp,application/pdf" (change)="pickFile($event, 'report')">
          </label>
          <div class="row">
            <button type="submit" class="danger" [disabled]="busy() || !reportText.trim()">{{ 'report.send' | t }}</button>
            <button type="button" class="secondary" (click)="reportDlg.close()">{{ 'common.cancel' | t }}</button>
          </div>
        </form>
      </dialog>
    </main>`,
})
export class RequestDetailComponent implements OnInit {
  id = input.required<string>();
  @ViewChild('rejectDlg') rejectDlg!: ElementRef<HTMLDialogElement>;
  @ViewChild('referredDlg') referredDlg!: ElementRef<HTMLDialogElement>;
  @ViewChild('disputeDlg') disputeDlg!: ElementRef<HTMLDialogElement>;
  @ViewChild('reportDlg') reportDlg!: ElementRef<HTMLDialogElement>;

  api = inject(Api);
  i18n = inject(I18n);
  private toast = inject(Toast);
  isAdmin = inject(AuthService).role() === 'ADMIN';
  /** Your side on this request (a person with both roles can be either, depending on the request). */
  get role(): 'CANDIDATE' | 'REFERRER' | 'ADMIN' | null {
    const side = this.req()?.viewerSide;
    return side === 'CANDIDATE' || side === 'REFERRER' || side === 'ADMIN' ? side : this.isAdmin ? 'ADMIN' : null;
  }
  get isCandidate() { return this.role === 'CANDIDATE'; }
  get isReferrer() { return this.role === 'REFERRER'; }

  req = signal<RequestView | null>(null);
  history = signal<HistoryEntry[]>([]);
  busy = signal(false);
  reasons: RejectionReason[] = ['ROLE_NOT_APPLICABLE', 'CV_NOT_MATCH', 'CV_NEEDS_IMPROVEMENT', 'OTHER'];
  rejectReason = signal<RejectionReason>('ROLE_NOT_APPLICABLE');
  feedback = '';
  needsFeedback = computed(() => this.rejectReason() === 'CV_NEEDS_IMPROVEMENT' || this.rejectReason() === 'OTHER');

  get reportReasons(): ReportReason[] {
    return this.isCandidate ? ['DID_NOT_REFER', 'FAKE_PROFILE', 'ABUSE', 'OTHER'] : ['DID_NOT_PAY', 'FAKE_PROFILE', 'ABUSE', 'OTHER'];
  }
  reportReason: ReportReason = 'FAKE_PROFILE';
  reportText = '';
  disputeText = '';
  private reportFiles: File[] = [];

  /** payoutMode is locked at acceptance, so it tells us the request was accepted at some point. */
  wasAccepted = computed(() => !!this.req()?.payoutMode);
  chatWritable = computed(() => {
    const r = this.req();
    // a completed request's chat stays open for a while, to prepare for the interview
    return CHAT_WRITABLE.includes(r?.status as RequestStatus) || (!!r?.chatOpenUntil && new Date(r.chatOpenUntil) > new Date());
  });
  showPayment = computed(() => {
    const r = this.req();
    // a free referral (price 0) has no payment
    return !!r && r.price !== 0 && PAYMENT_STAGE.includes(r.status) && !r.awaitingInterviewConfirm;
  });

  closedReason = computed(() => {
    const r = this.req();
    if (!r || !['CLOSED_BY_REFERRER', 'EXPIRED', 'OPPORTUNITY_DELETED', 'CANCELLED'].includes(r.status)) return null;
    const last = [...this.history()].reverse().find(h => h.toStatus === r.status);
    return last?.reasonCode && this.i18n.has('reason.' + last.reasonCode) ? this.i18n.t('reason.' + last.reasonCode) : null;
  });
  rejectFeedback = computed(() => this.history().find(h => h.toStatus === 'REJECTED')?.reasonText ?? null);

  ngOnInit() {
    const id = Number(this.id());
    this.api.request(id).subscribe(r => {
      // Opening a new request moves it to UNDER_REVIEW so the candidate sees it's being looked at.
      if (r.viewerSide === 'REFERRER' && r.status === 'REQUESTED') this.run(this.api.openRequest(id), false);
      else this.apply(r);
    });
    this.loadHistory();
  }

  reload() {
    this.api.request(Number(this.id())).subscribe(r => this.apply(r));
    this.loadHistory();
  }

  private apply(r: RequestView) {
    this.req.set(r);
    if (!this.reportReasons.includes(this.reportReason)) this.reportReason = this.reportReasons[0];
  }

  loadHistory() { this.api.history(Number(this.id())).subscribe(h => this.history.set(h)); }

  run(call: Observable<RequestView>, toastOnOk = true) {
    this.busy.set(true);
    call.subscribe({
      next: r => {
        this.apply(r);
        this.busy.set(false);
        this.loadHistory();
        if (toastOnOk) this.toast.ok(this.i18n.t('status.' + r.status));
      },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); this.reload(); },
    });
  }

  reject() {
    const r = this.req();
    if (!r) return;
    this.rejectDlg.nativeElement.close();
    this.run(this.api.reject(r.id, this.rejectReason(), this.feedback.trim() || undefined));
  }

  pickFile(ev: Event, _target: 'report') {
    this.reportFiles = Array.from((ev.target as HTMLInputElement).files ?? []).slice(0, 10);
  }

  cannotRefer() {
    const r = this.req();
    if (!r || !confirm(this.i18n.t('req.ask.cannotReferConfirm'))) return;
    this.run(this.api.cannotRefer(r.id));
  }

  markReferred() {
    const r = this.req();
    if (!r) return;
    this.referredDlg.nativeElement.close();
    this.run(this.api.markReferred(r.id));
  }

  dispute() {
    const r = this.req();
    if (!r) return;
    this.disputeDlg.nativeElement.close();
    this.busy.set(true);
    this.api.disputeInterview(r.id, this.disputeText.trim() || undefined).subscribe({
      next: () => { this.busy.set(false); this.toast.ok(this.i18n.t('report.sent')); this.reload(); },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  report() {
    const r = this.req();
    if (!r) return;
    this.reportDlg.nativeElement.close();
    this.busy.set(true);
    const uploads = this.reportFiles.map(f => new Promise<number>((res, rej) =>
      this.api.upload('REPORT_ATTACHMENT', f).subscribe({ next: x => res(x.id), error: rej })));
    Promise.all(uploads).then(ids => {
      this.api.createReport(r.id, this.reportReason, this.reportText.trim(), ids).subscribe({
        next: () => { this.busy.set(false); this.reportText = ''; this.toast.ok(this.i18n.t('report.sent')); this.reload(); },
        error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
      });
    }).catch(e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); });
  }

  openFile(fileId: number) {
    this.api.downloadUrl(fileId).subscribe({ next: d => window.open(d.url, '_blank', 'noopener'), error: e => this.toast.err(this.i18n.error(e)) });
  }
}
