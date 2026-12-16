import { Component, OnInit, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { LinkedinState } from '../../core/api.models';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast } from '../../shared/shared';
import { copyText } from '../../core/clipboard';
import { GoogleButtonComponent } from './google-sign-in';

/**
 * The two sign-up steps, side by side and independent: each has its own status and its own actions,
 * and either can be done first.
 * 1. Email: confirmed by Google (sign up or link Google) or by the emailed link.
 * 2. LinkedIn: add the profile, send our page a code from it, our team confirms.
 */
@Component({
  selector: 'app-account-setup',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe, GoogleButtonComponent],
  styles: [`
    .steps { display: grid; gap: 1rem; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); align-items: start; }
    .head { display: flex; gap: .6rem; align-items: center; justify-content: space-between; flex-wrap: wrap; }
    .num { display: inline-grid; place-items: center; width: 1.7rem; height: 1.7rem; border-radius: 50%;
      background: var(--brand-soft); color: var(--brand); font-weight: 700; font-size: .9rem; margin-right: .45rem; }
    .num.done { background: var(--good, #16a34a); color: #fff; }
    h2 { margin: 0; font-size: 1.1rem; display: flex; align-items: center; }
    .code { font-size: 2.2rem; font-weight: 700; color: var(--brand); letter-spacing: .08em; }
    .value { overflow-wrap: anywhere; }
    .how { margin: 0; padding-inline-start: 1.2rem; display: flex; flex-direction: column; gap: .2rem; }
    .msg { border: 1px dashed var(--line); border-radius: var(--radius-sm); padding: .5rem .75rem; font-size: .9rem; }
  `],
  template: `
    <main class="container stack">
      <div>
        <h1>{{ 'setup.title' | t }}</h1>
        <p class="muted">{{ 'setup.intro' | t }}</p>
      </div>
      @if (welcome) { <div class="notice good">{{ 'setup.welcome' | t }}</div> }

      <div class="steps">
        <!-- step 1: the Google email (username accounts, e.g. admins, have none) -->
        @if (me()?.email) {
        <section class="card stack" aria-labelledby="step-email">
          <div class="head">
            <h2 id="step-email"><span class="num" [class.done]="emailDone()">{{ emailDone() ? '✓' : '1' }}</span>{{ 'setup.emailTitle' | t }}</h2>
            <span class="badge" [attr.data-tone]="emailDone() ? 'good' : 'warn'">{{ (emailDone() ? 'setup.email.VERIFIED' : 'setup.email.UNVERIFIED') | t }}</span>
          </div>
          <div class="value" dir="ltr"><strong>{{ me()?.email }}</strong></div>
          @if (me()?.googleLinked) {
            <span class="muted small">{{ 'setup.googleLinked' | t }}</span>
          }
          @if (!emailDone()) {
            <p class="small">{{ 'setup.emailPending' | t }}</p>
            <button class="secondary" (click)="resend()" [disabled]="busy()">{{ 'verifyEmail.resend' | t }}</button>
          } @else {
            <p class="small muted">{{ 'setup.emailDoneText' | t }}</p>
          }
          @if (!me()?.googleLinked) {
            <app-google-button [hint]="'setup.linkGoogleHint' | t" (credential)="linkGoogle($event)" />
          }
        </section>
        } @else {
          <section class="card stack" aria-labelledby="step-username">
            <div class="head"><h2 id="step-username"><span class="num done">✓</span>{{ 'auth.username' | t }}</h2></div>
            <div class="value" dir="ltr"><strong>&#64;{{ me()?.username }}</strong></div>
            <p class="small muted">{{ 'setup.noEmailText' | t }}</p>
          </section>
        }

        <!-- step 2: LinkedIn -->
        <section class="card stack" aria-labelledby="step-linkedin">
          <div class="head">
            <h2 id="step-linkedin"><span class="num" [class.done]="liStatus() === 'VERIFIED'">{{ liStatus() === 'VERIFIED' ? '✓' : '2' }}</span>{{ 'setup.linkedinTitle' | t }}</h2>
            <span class="badge" [attr.data-tone]="liTone()">{{ 'setup.li.' + liStatus() | t }}</span>
          </div>

          @if (li(); as l) {
            @if (l.status === 'VERIFIED') {
              <a class="value" [href]="l.linkedinUrl" target="_blank" rel="noopener" dir="ltr">{{ l.linkedinUrl }}</a>
              <p class="small muted">{{ 'setup.liDoneText' | t }}</p>
            } @else {
              @if (l.status === 'REJECTED' && l.check?.reason) {
                <div class="notice bad">{{ 'verify.reason' | t: { reason: l.check!.reason } }}</div>
              }
              <form class="stack" (ngSubmit)="saveUrl()">
                <label>{{ 'auth.linkedin' | t }}
                  <input name="li" [(ngModel)]="url" type="url" dir="ltr" placeholder="https://www.linkedin.com/in/your-name">
                </label>
                @if (urlChanged()) {
                  <button type="submit" [class.secondary]="!!l.linkedinUrl" [disabled]="busy()">{{ 'setup.saveLinkedin' | t }}</button>
                }
              </form>

              @if (l.linkedinUrl && !urlChanged()) {
                @if (l.status === 'PENDING' && l.check && !l.check.expired) {
                  <div class="code mono" dir="ltr">{{ l.check.otp }}</div>
                  <ol class="small how">
                    <li>{{ 'verify.howTo1' | t }}</li><li>{{ 'verify.howTo2' | t }}</li><li>{{ 'verify.howTo3' | t }}</li>
                  </ol>
                  <div class="msg" dir="ltr">{{ 'verify.message' | t: { code: l.check.otp } }}</div>
                  <a class="btn" [href]="l.check.platformLinkedinUrl" target="_blank" rel="noopener" (click)="copyMessage(l.check.otp)">{{ 'verify.copyAndOpen' | t }} ↗</a>
                  <p class="small muted">{{ 'verify.instructions' | t: { linkedin: l.linkedinUrl } }}</p>
                  <span class="muted small">{{ 'verify.expires' | t: { t: i18n.date(l.check.expiresAt) } }}</span>
                  @if (l.check.companyName) { <span class="muted small">{{ 'setup.sameAsWork' | t: { company: l.check.companyName } }}</span> }
                } @else {
                  @if (l.status === 'PENDING' && l.check?.expired) { <div class="notice bad">{{ 'verify.expired' | t }}</div> }
                  <p class="small">{{ 'setup.liHow' | t }}</p>
                  <button (click)="getCode()" [disabled]="busy()">{{ 'verify.generate' | t }}</button>
                }
              }
            }
          } @else {
            <span class="muted small">…</span>
          }
          @if (isReferrer()) {
            <p class="small muted">{{ 'setup.referrerNote' | t }} <a routerLink="/referrer/verification">{{ 'setup.workCheck' | t }}</a></p>
          }
        </section>
      </div>

      <p class="small muted">{{ 'setup.independent' | t }}</p>
      <div class="row"><a class="btn secondary" [routerLink]="auth.homeFor()">{{ 'setup.continue' | t }}</a></div>
    </main>`,
})
export class AccountSetupComponent implements OnInit {
  private api = inject(Api);
  auth = inject(AuthService);
  private toast = inject(Toast);
  i18n = inject(I18n);
  welcome = inject(ActivatedRoute).snapshot.queryParamMap.has('welcome');

  me = this.auth.user;
  li = signal<LinkedinState | null>(null);

  /** Copies "My ProLink verification code is …"; the link itself then opens our LinkedIn page. */
  copyMessage(code?: string) {
    copyText(this.i18n.t('verify.message', { code: code ?? '' }));
    this.toast.ok(this.i18n.t('verify.copied'));
  }
  busy = signal(false);
  url = '';

  emailDone = computed(() => !!this.me()?.emailVerified);
  liStatus = computed(() => this.li()?.status ?? this.me()?.linkedinStatus ?? 'NOT_ADDED');
  liTone = computed(() => ({ VERIFIED: 'good', PENDING: 'info', REJECTED: 'bad' } as Record<string, string>)[this.liStatus()] ?? 'warn');
  isReferrer = computed(() => this.auth.holds('REFERRER'));

  ngOnInit() {
    this.api.me().subscribe({ next: me => this.auth.setUser({ ...this.auth.user(), ...me }), error: () => {} });
    this.api.linkedin().subscribe({ next: l => this.setLi(l), error: e => this.toast.err(this.i18n.error(e)) });
  }

  urlChanged() {
    const now = this.li()?.linkedinUrl ?? '';
    return this.url.trim() !== '' && this.url.trim().replace(/\/+$/, '').toLowerCase() !== now.toLowerCase();
  }

  private setLi(l: LinkedinState) {
    this.li.set(l);
    this.url = l.linkedinUrl ?? '';
    const me = this.auth.user();
    if (me) this.auth.setUser({ ...me, linkedinStatus: l.status, linkedinUrl: l.linkedinUrl });
  }

  private run<T>(call: import('rxjs').Observable<T>, ok: (v: T) => void) {
    this.busy.set(true);
    call.subscribe({
      next: v => { this.busy.set(false); ok(v); },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  saveUrl() {
    if (!this.url.trim()) { this.toast.err(this.i18n.t('err.LINKEDIN_REQUIRED')); return; }
    this.run(this.api.setLinkedin(this.url.trim()), l => { this.setLi(l); this.toast.ok(this.i18n.t('setup.linkedinSaved')); });
  }

  getCode() {
    this.run(this.api.startLinkedin(), l => this.setLi(l));
  }

  resend() {
    this.run(this.api.resendVerification(), () => this.toast.ok(this.i18n.t('verifyEmail.resent')));
  }

  linkGoogle(idToken: string) {
    this.run(this.api.linkGoogle(idToken), me => {
      this.auth.setUser({ ...this.auth.user(), ...me });
      this.toast.ok(this.i18n.t('setup.googleLinkedOk'));
    });
  }
}
