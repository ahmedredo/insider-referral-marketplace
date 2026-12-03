import { Component, DestroyRef, OnInit, computed, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { NavigationEnd, Router, RouterLink } from '@angular/router';
import { debounceTime, filter, merge } from 'rxjs';
import { Api } from '../../core/api.service';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Realtime } from '../../core/realtime.service';
import { Toast } from '../../shared/shared';

/** Shown on every page while the account is waiting for review, or was not approved (with the reason). */
@Component({
  selector: 'app-account-banner',
  standalone: true,
  imports: [RouterLink, TranslatePipe],
  styles: [`
    .banner { max-width: 1180px; margin: .75rem auto 0; padding: 0 1rem; }
    .notice { display: flex; gap: .75rem; align-items: flex-start; flex-wrap: wrap; }
    .text { flex: 1; min-width: 220px; }
    .text p { margin: .2rem 0 0; color: var(--text); }
  `],
  template: `
    @if (me(); as m) {
      @if (m.role !== 'ADMIN' && m.approvalStatus === 'PENDING') {
        <div class="banner" role="status">
          <div class="notice warn">
            <span aria-hidden="true">⏳</span>
            <div class="text"><strong>{{ 'approval.pendingTitle' | t }}</strong><p class="small">{{ 'approval.pendingText' | t }}</p></div>
            <a class="btn secondary small" [routerLink]="profileLink()">{{ 'approval.checkProfile' | t }}</a>
          </div>
        </div>
      } @else if (m.role !== 'ADMIN' && m.approvalStatus === 'REJECTED') {
        <div class="banner" role="alert">
          <div class="notice bad">
            <span aria-hidden="true">⚠️</span>
            <div class="text">
              <strong>{{ 'approval.rejectedTitle' | t }}</strong>
              <p class="small">{{ 'rejectReason.' + m.approvalReason | t }}</p>
              @if (m.approvalNote) { <p class="small user-text">“{{ m.approvalNote }}”</p> }
              <p class="small muted">{{ 'approval.fixHint' | t }}</p>
            </div>
            <div class="row">
              <a class="btn secondary small" [routerLink]="profileLink()">{{ 'approval.editProfile' | t }}</a>
              <button class="small" (click)="again()" [disabled]="busy()">{{ 'approval.reviewAgain' | t }}</button>
            </div>
          </div>
        </div>
      }
      @if (m.role !== 'ADMIN' && !onSetupPage() && ((m.email && m.emailVerified === false) || (m.linkedinStatus && m.linkedinStatus !== 'VERIFIED'))) {
        <div class="banner" role="status">
          <div class="notice">
            <span aria-hidden="true">📝</span>
            <div class="text"><strong>{{ 'setup.bannerTitle' | t }}</strong>
              <p class="small">
                @if ((m.email && m.emailVerified === false)) { <span>✉️ {{ 'setup.bannerEmail' | t: { email: m.email } }}</span> }
                @if ((m.email && m.emailVerified === false) && m.linkedinStatus && m.linkedinStatus !== 'VERIFIED') { <br> }
                @if (m.linkedinStatus && m.linkedinStatus !== 'VERIFIED') { <span>🔗 {{ 'setup.bannerLi.' + m.linkedinStatus | t }}</span> }
              </p></div>
            <div class="row">
              @if ((m.email && m.emailVerified === false)) {
                <button class="small secondary" (click)="resend()" [disabled]="busy()">{{ 'verifyEmail.resend' | t }}</button>
              }
              <a class="btn small" routerLink="/account">{{ 'setup.open' | t }}</a>
            </div>
          </div>
        </div>
      }
    }`,
})
export class AccountBannerComponent implements OnInit {
  private auth = inject(AuthService);
  private api = inject(Api);
  private router = inject(Router);
  private realtime = inject(Realtime);
  private toast = inject(Toast);
  private i18n = inject(I18n);
  private destroyRef = inject(DestroyRef);
  me = this.auth.user;
  busy = signal(false);
  private url = signal(this.router.url);
  onSetupPage = computed(() => this.url().split('?')[0] === '/account');
  profileLink = computed(() => (this.auth.holds('REFERRER') && !this.auth.holds('CANDIDATE') ? '/referrer/profile' : '/candidate/profile'));

  ngOnInit() {
    // keep the review status fresh: on start, on every page change and when a notification arrives
    merge(this.router.events.pipe(filter(e => e instanceof NavigationEnd)), this.realtime.notifications$)
      .pipe(debounceTime(300), filter(() => this.auth.loggedIn()), takeUntilDestroyed(this.destroyRef))
      .subscribe(() => { this.url.set(this.router.url); this.refresh(); });
    if (this.auth.loggedIn()) this.refresh();
  }

  private refresh() {
    this.api.me().subscribe({ next: me => this.auth.setUser({ ...this.auth.user(), ...me }), error: () => {} });
  }

  resend() {
    this.busy.set(true);
    this.api.resendVerification().subscribe({
      next: () => { this.busy.set(false); this.toast.ok(this.i18n.t('verifyEmail.resent')); },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  again() {
    this.busy.set(true);
    this.api.reviewAgain().subscribe({
      next: me => { this.busy.set(false); this.auth.setUser({ ...this.auth.user(), ...me }); this.toast.ok(this.i18n.t('approval.sentAgain')); },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }
}
