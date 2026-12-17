import { Component, ElementRef, OnInit, ViewChild, computed, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { ChatSummary, Interest, OfferCard, Opportunity, PayoutPreview, ReferrerProfile } from '../../core/api.models';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { CvLinksComponent } from '../candidate/cv-links.component';
import { AvatarComponent } from '../../shared/avatar.component';
import { ReferrerNamePipe, Toast, TrackRecordComponent, SkeletonComponent } from '../../shared/shared';

import { CapacityMode, CapacityModeComponent } from '../../shared/capacity-mode.component';
import { PostingHoldComponent } from '../../shared/posting-hold.component';
import { JobChatsComponent } from '../requests/job-chats.component';

import { Observable, of, switchMap } from 'rxjs';
import { LinkedinState } from '../../core/api.models';
@Component({
  selector: 'app-opportunity-detail',
  standalone: true,
  imports: [CapacityModeComponent, FormsModule, RouterLink, TranslatePipe, TrackRecordComponent, ReferrerNamePipe, SkeletonComponent, CvLinksComponent, AvatarComponent, PostingHoldComponent, JobChatsComponent],
  styles: [`
    .avatar { width: 44px; height: 44px; border-radius: 50%; background: var(--brand-soft); color: var(--brand);
      display: grid; place-items: center; font-weight: 700; flex: none; }
  `],
  template: `
    <main class="container stack">
      @if (opp(); as o) {
        <section class="card stack">
          <div class="muted">{{ o.companyName }}@if (o.industry) { · {{ o.industry.name }} }</div>
          <h1>{{ o.title }}</h1>
          <div class="row small">
            @if (o.specialization) {
              <a class="badge" [routerLink]="['/opportunities']" [queryParams]="{ specialization: o.specialization.code }"
                 [title]="'tx.moreLikeThis' | t">{{ o.field?.name }} › {{ o.specialization.name }}</a>
            }
            @if (o.seniority) { <span class="badge" data-tone="muted">{{ 'seniority.' + o.seniority | t }}</span> }
            @if (o.location) { <span class="muted">{{ o.location }}</span> }
            @if (o.jobLink) { <a [href]="o.jobLink" target="_blank" rel="noopener">{{ 'opp.jobLink' | t }} ↗</a> }
          </div>
          <div class="row small">
            @if (o.internal) { <span class="badge" data-tone="info">{{ 'opp.internal' | t }}</span> }
            @if (o.employmentType) { <span class="badge" data-tone="muted">{{ 'employment.' + o.employmentType | t }}</span> }
            @if (o.workMode) { <span class="badge" data-tone="muted">{{ 'workMode.' + o.workMode | t }}</span> }
            @if (o.applicationDeadline) {
              <span class="badge" [attr.data-tone]="o.deadlinePassed ? 'bad' : 'muted'">
                {{ (o.deadlinePassed ? 'opp.deadlinePassed' : 'opp.applyBy') | t: { d: i18n.date(o.applicationDeadline, false) } }}</span>
            }
          </div>
          @if (auth.holds('CANDIDATE')) {
            <div>
              <button class="secondary small" (click)="toggleFollow(o.companyId)" [disabled]="followBusy()">
                {{ (following() ? 'opp.unfollowCompany' : 'opp.followCompany') | t: { company: o.companyName } }}</button>
            </div>
          }
          @if (o.skills.length) {
            <div class="row small" style="gap:.35rem">
              <span class="muted">{{ 'post.requirements' | t }}:</span>
              @for (s of o.skills; track s) {
                <a class="badge" data-tone="muted" [routerLink]="['/opportunities']" [queryParams]="{ skill: s }">{{ s }}</a>
              }
            </div>
          }
          @if (o.description) { <p class="user-text" style="white-space:pre-line">{{ o.description }}</p> }
        </section>

        <!-- the chats about this job, right on the job: each side's own -->
        @if (seekerChats().length > 0) {
          <section class="card stack" style="gap:.4rem">
            <h3 style="margin:0">💬 {{ 'jc.yourChat' | t }}</h3>
            <app-job-chats [chats]="seekerChats()" />
          </section>
        }
        @if (referrerChats().length > 0) {
          <section class="card stack" style="gap:.4rem">
            <h3 style="margin:0">💬 {{ 'jc.withCandidates' | t }}</h3>
            <app-job-chats [chats]="referrerChats()" />
          </section>
        }

        @if (canJoin()) {
          <section class="card stack" id="join">
            <h3>{{ 'post.join' | t }}</h3>
            <app-posting-hold />
            <div class="row">
              <label>{{ 'post.price' | t }} <input type="number" min="0" [(ngModel)]="join.price" name="jp" (ngModelChange)="loadPreview()"
                                                   [readonly]="joinFee() === 0"></label>
              <label>{{ 'post.capacity' | t }} <input type="number" min="1" max="500" [(ngModel)]="join.capacity" name="jc"></label>
            </div>
            <label class="inline"><input type="checkbox" [checked]="joinFee() === 0" (change)="setJoinNoFee($any($event.target).checked)">
              <span>{{ 'post.noFee' | t }}</span></label>
            <div>
              <app-capacity-mode [(value)]="join.capacityMode" [capacity]="join.capacity" name="joinMode" />
            </div>
            @if (preview(); as pv) {
              @if (joinFee() === 0) {
              } @else if (pv.maxPrice !== undefined && (joinFee() ?? 0) > pv.maxPrice) {
                <p class="small" style="color:var(--danger)">{{ 'post.priceTooHigh' | t: { max: pv.maxPrice } }}</p>
              } @else {
                <p class="muted small">{{ 'post.net' | t: { direct: pv.directNet, platform: pv.platformNet } }}</p>
              }
            }
            <div><button (click)="joinOpp()">{{ 'post.join' | t }}</button></div>
          </section>
        }

        <h2>{{ 'opp.chooseReferrer' | t }}</h2>
        @if (offers().length === 0) { <div class="empty"><span class="icon" aria-hidden="true">📭</span><span>{{ 'common.empty' | t }}</span></div> }
        <div class="grid">
          @for (c of offers(); track c.offerId) {
            <article class="card stack">
              <div class="row">
                <app-avatar [fileId]="c.referrer.photoFileId" [size]="44" [fallback]="c.referrer.anonymous ? '?' : c.referrer.displayName.charAt(0)" />
                <div>
                  <strong>{{ c.referrer | refName }}</strong>
                  <div class="muted small">@if (c.referrer.roleTitle) { {{ c.referrer.roleTitle }} · }{{ c.referrer.companyName }}</div>
                </div>
              </div>
              <div class="row small">
                @if (c.referrer.verifiedProfile) { <span class="badge verified">✓ {{ 'opp.verified' | t }}</span> }
              </div>
              <app-track [stats]="c.referrer.stats" />
              @if (c.referrer.stats.avgResponseMinutes != null) {
                <span class="muted small">{{ 'opp.responseTime' | t: { t: duration(c.referrer.stats.avgResponseMinutes) } }}</span>
              }
              <div class="row spread">
                <strong>{{ i18n.price(c.price) }}</strong>
                <span class="small" [class.muted]="c.status !== 'FULL'">
                  @if (c.capacityMode === 'AT_A_TIME') {
                    {{ c.status === 'FULL' ? ('opp.fullNow' | t) : ('opp.openNow' | t: { n: c.remainingCapacity, cap: c.capacity }) }}
                  } @else {
                    {{ c.status === 'FULL' ? ('opp.full' | t) : ('opp.remaining' | t: { n: c.remainingCapacity }) }}
                  }
                </span>
              </div>
              @if (auth.holds('CANDIDATE')) {
                <button (click)="openRequest(c)" [disabled]="c.status !== 'OPEN' || o.deadlinePassed">{{ 'opp.request' | t }}</button>
              }
            </article>
          }
        </div>
        @if (!auth.loggedIn()) {
          <p class="notice">{{ 'opp.loginToRequest' | t }} <a routerLink="/login">{{ 'nav.login' | t }}</a></p>
        }
      } @else {
        <app-skeleton />
      }

      <dialog #dlg>
        <form class="stack" (ngSubmit)="send()">
          <h2>{{ 'opp.requestTitle' | t }}</h2>
          @if (selected(); as s) {
            <p class="muted">{{ s.referrer | refName }} · {{ i18n.price(s.price) }}</p>
          }
          <label>{{ 'opp.message' | t }} <span class="muted small">({{ 'common.optional' | t }})</span>
            <textarea name="msg" [(ngModel)]="message" maxlength="2000" rows="3" [placeholder]="'opp.messagePlaceholder' | t"></textarea>
            <span class="muted small">{{ 'opp.messageHint' | t }}</span>
          </label>
          @if (!auth.user()?.linkedinUrl) {
            <label>{{ 'auth.linkedin' | t }}
              <input name="reqLi" type="url" [(ngModel)]="requestLinkedin" dir="ltr" placeholder="https://www.linkedin.com/in/your-name">
              <span class="muted small">{{ 'setup.requestLiHint' | t }}</span>
            </label>
          }
          <div class="stack" style="gap:.4rem">
            <span style="font-weight:600;font-size:.88rem">{{ 'cv.which' | t }}</span>
            @if (dialogOpen()) { <app-cv-links mode="pick" [(selectedId)]="cvId" /> }
          </div>
          @if (requestError()) { <div class="notice bad">{{ requestError() }}</div> }
          <div class="row">
            <button type="submit" [disabled]="sending() || !cvId()">{{ 'common.submit' | t }}</button>
            <button type="button" class="secondary" (click)="dlg.close()">{{ 'common.cancel' | t }}</button>
          </div>
        </form>
      </dialog>
    </main>`,
})
export class OpportunityDetailComponent implements OnInit {
  id = input.required<string>();
  @ViewChild('dlg') dlg!: ElementRef<HTMLDialogElement>;

  private api = inject(Api);
  private router = inject(Router);
  private toast = inject(Toast);
  auth = inject(AuthService);
  i18n = inject(I18n);

  opp = signal<Opportunity | null>(null);
  offers = signal<OfferCard[]>([]);
  myProfile = signal<ReferrerProfile | null>(null);
  preview = signal<PayoutPreview | null>(null);
  selected = signal<OfferCard | null>(null);
  sending = signal(false);
  requestError = signal('');
  message = '';
  /** Asked only when the account has no LinkedIn profile yet. */
  requestLinkedin = '';
  /** The CV link chosen in the request box. */
  cvId = signal<number | null>(null);
  dialogOpen = signal(false);
  join: { price?: number; capacity?: number; capacityMode: CapacityMode } = { capacity: 10, capacityMode: 'TOTAL' };

  /** Verified referrer from the same company who hasn't joined yet. */
  canJoin = computed(() => {
    const p = this.myProfile();
    const o = this.opp();
    return !!p && !!o && p.verificationStatus === 'VERIFIED' && p.companyId === o.companyId && o.status === 'OPEN';
  });

  following = signal(false);
  followBusy = signal(false);
  private interestList: Interest[] = [];

  /** My chat(s) as a job seeker about this job. */
  seekerChats = signal<ChatSummary[]>([]);
  /** My chats with candidates on this job, as a referrer. */
  referrerChats = signal<ChatSummary[]>([]);

  ngOnInit() {
    this.init();
  }

  private init() {
    const id = Number(this.id());
    this.api.opportunity(id).subscribe(o => this.opp.set(o));
    this.loadOffers();
    if (this.auth.holds('CANDIDATE')) {
      this.api.chats('CANDIDATE').subscribe({ next: l => this.seekerChats.set(l.filter(c => c.request.opportunity.id === id)), error: () => {} });
    }
    if (this.auth.holds('REFERRER')) {
      this.api.chats('REFERRER').subscribe({ next: l => this.referrerChats.set(l.filter(c => c.request.opportunity.id === id)), error: () => {} });
    }
    if (this.auth.holds('REFERRER')) {
      this.api.referrerProfile().subscribe(p => this.myProfile.set(p));
      this.api.myOffers().subscribe(list => {
        if (list.some(m => m.opportunity.id === id && m.status !== 'DELETED')) this.myProfile.set(null);
      });
      this.loadPreview();
    }
    if (this.auth.holds('CANDIDATE')) {
      this.api.opportunity(id).subscribe(o => this.api.interests().subscribe(list => {
        this.interestList = list;
        this.following.set(list.some(i => this.companyOnly(i, o.companyId)));
      }));
    }
  }

  /** An alert on the company alone (no profession, industry, keyword or level). */
  private companyOnly(i: { companyId?: number | null; field?: string | null; specialization?: string | null; industry?: string | null;
                           keyword?: string | null; seniority?: string | null }, companyId: number) {
    return i.companyId === companyId && !i.field && !i.specialization && !i.industry && !i.keyword && !i.seniority;
  }

  /** "Tell me about new jobs at this company": a company-only interest. */
  toggleFollow(companyId: number) {
    const next = this.following()
      ? this.interestList.filter(i => !this.companyOnly(i, companyId))
      : [...this.interestList, { companyId }];
    this.followBusy.set(true);
    this.api.replaceInterests(next).subscribe({
      next: list => {
        this.interestList = list;
        this.following.set(!this.following());
        this.followBusy.set(false);
        this.toast.ok(this.i18n.t(this.following() ? 'opp.followed' : 'common.saved'));
      },
      error: e => { this.followBusy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  loadOffers() { this.api.offers(Number(this.id())).subscribe(o => this.offers.set(o)); }
  /** 0 is a free referral; empty means the default fee. */
  joinFee() { const p = this.join.price as unknown; return p === null || p === undefined || p === '' ? undefined : Number(p); }
  loadPreview() { this.api.payoutPreview(this.joinFee()).subscribe(p => this.preview.set(p)); }
  /** "No consultation fee": the fee becomes 0; unticking puts the last fee back. */
  private lastJoinFee = 200;
  setJoinNoFee(free: boolean) {
    const now = this.joinFee();
    if (free && now) this.lastJoinFee = now;
    this.join.price = free ? 0 : this.lastJoinFee;
    this.loadPreview();
  }

  duration(min: number) {
    return min < 60 ? `${min} min` : min < 1440 ? `${Math.round(min / 60)} h` : `${Math.round(min / 1440)} d`;
  }

  joinOpp() {
    if (!this.join.capacity) { this.toast.err(this.i18n.t('common.fixForm')); return; }
    this.api.joinOpportunity(Number(this.id()), { price: this.joinFee(), capacity: this.join.capacity!, capacityMode: this.join.capacityMode }).subscribe({
      next: () => { this.toast.ok(this.i18n.t('post.joined')); this.myProfile.set(null); this.loadOffers(); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  openRequest(c: OfferCard) {
    this.selected.set(c);
    this.message = '';
    this.requestError.set('');
    this.dialogOpen.set(true);
    this.dlg.nativeElement.showModal();
    this.dlg.nativeElement.addEventListener('close', () => this.dialogOpen.set(false), { once: true });
  }


  send() {
    const offer = this.selected();
    const cvId = this.cvId();
    if (!offer || !cvId) return;
    const needLi = !this.auth.user()?.linkedinUrl;
    if (needLi && !this.requestLinkedin.trim()) { this.requestError.set(this.i18n.t('err.LINKEDIN_REQUIRED')); return; }
    this.sending.set(true);
    this.requestError.set('');
    // a LinkedIn link typed here is saved on the account (sign-up step 2 can then verify it)
    const saveLi: Observable<LinkedinState | null> = needLi ? this.api.setLinkedin(this.requestLinkedin.trim()) : of(null);
    saveLi.pipe(switchMap(l => {
      const me = this.auth.user();
      if (l && me) this.auth.setUser({ ...me, linkedinUrl: l.linkedinUrl, linkedinStatus: l.status });
      return this.api.createRequest({ offerId: offer.offerId, cvId, message: this.message || undefined });
    })).subscribe({
      next: r => {
        this.dlg.nativeElement.close();
        this.toast.ok(this.i18n.t('opp.requestSent'));
        this.router.navigate(['/requests', r.id]);
      },
      error: e => { this.requestError.set(this.i18n.error(e)); this.sending.set(false); },
    });
  }
}
