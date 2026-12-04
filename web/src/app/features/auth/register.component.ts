import { Component, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { Me } from '../../core/api.models';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { CompanyChoice, CompanyPickerComponent } from '../../shared/company-picker.component';
import { GoogleButtonComponent, GoogleSignIn } from './google-sign-in';

type SignUpAs = 'CANDIDATE' | 'REFERRER';

/**
 * Sign-up in three short steps: what you want to do (look for a job / refer people — referrers can always look
 * for a job too), Continue with Google (no password), then one page about you. Referrers add where they work and
 * how job seekers see them (their name, or anonymous under a name they pick); the company code is on the next page.
 */
@Component({
  selector: 'app-register',
  standalone: true,
  imports: [ReactiveFormsModule, RouterLink, TranslatePipe, GoogleButtonComponent, CompanyPickerComponent],
  styles: [`
    .choice-title { font-weight: 650; display: block; }
    .included { color: var(--brand); font-size: .8rem; font-weight: 600; }
    .chips { display: flex; flex-wrap: wrap; gap: .4rem; }
    .section { font-weight: 650; font-size: .95rem; margin-top: .35rem; }
  `],
  template: `
    <main class="container narrow">
      <section class="card stack">
        <h1>{{ 'signup.title' | t }}</h1>
        @if (error()) { <div class="notice bad">{{ error() }}</div> }
        @if (g.pending(); as p) {
          <div class="notice good row spread">
            <span>{{ 'signup.googleAs' | t: { email: p.email ?? '' } }}</span>
            <button type="button" class="link small" (click)="cancelGoogle()">{{ 'signup.change' | t }}</button>
          </div>
        }

        @switch (step()) {
          @case ('role') {
            <div class="stack" role="radiogroup" [attr.aria-label]="'auth.iAm' | t">
              <label class="choice" [class.chosen]="signUpAs() === 'CANDIDATE'">
                <input type="radio" name="as" [checked]="signUpAs() === 'CANDIDATE'" (change)="signUpAs.set('CANDIDATE')">
                <span><span class="choice-title">{{ 'signup.lookForJob' | t }}</span>
                  <span class="muted small">{{ 'signup.lookForJobText' | t }}</span></span>
              </label>
              <label class="choice" [class.chosen]="signUpAs() === 'REFERRER'">
                <input type="radio" name="as" [checked]="signUpAs() === 'REFERRER'" (change)="signUpAs.set('REFERRER')">
                <span><span class="choice-title">{{ 'signup.refer' | t }}</span>
                  <span class="muted small">{{ 'signup.referText' | t }}</span><br>
                  <span class="included">✓ {{ 'signup.jobSearchIncluded' | t }}</span></span>
              </label>
            </div>
            <button type="button" [disabled]="!signUpAs()" (click)="next()">{{ 'signup.continue' | t }}</button>
            <p class="muted small">{{ 'auth.haveAccount' | t }} <a routerLink="/login">{{ 'nav.login' | t }}</a></p>
          }
          @case ('google') {
            <p class="muted" style="margin:0">{{ 'signup.googleWhy' | t }}</p>
            <app-google-button (credential)="google($event)" />
            <button type="button" class="link small" style="align-self:flex-start" (click)="step.set('role')">← {{ 'signup.back' | t }}</button>
          }
          @case ('details') {
            <form class="stack" [formGroup]="form" (ngSubmit)="submit()">
              <div class="section">{{ 'signup.aboutYou' | t }}</div>
              <label>{{ 'auth.fullName' | t }} <input formControlName="fullName" autocomplete="name"></label>
              <label>{{ 'auth.linkedin' | t }}
                <input type="url" formControlName="linkedinUrl" placeholder="https://www.linkedin.com/in/your-name" dir="ltr">
              </label>

              @if (signUpAs() === 'REFERRER') {
                <div class="section">{{ 'signup.whereYouWork' | t }}</div>
                <div class="stack" style="gap:.35rem">
                  <span style="font-weight:600;font-size:.88rem">{{ 'verify.company' | t }}</span>
                  <app-company-picker [(value)]="company" />
                  <span class="muted small">{{ 'company.hint' | t }}</span>
                </div>
                <label>{{ 'verify.role' | t }} <input formControlName="roleTitle" autocomplete="organization-title"></label>
                <label class="inline">
                  <input type="checkbox" formControlName="showRoleTitle">
                  <span>{{ 'verify.showRoleTitle' | t }}<span class="hint" style="display:block">{{ 'ref.showRoleTitleHint' | t }}</span></span>
                </label>

                <div class="section">{{ 'signup.howToShow' | t }}</div>
                <label class="choice" [class.chosen]="!anonymous()">
                  <input type="radio" name="show" [checked]="!anonymous()" (change)="setAnonymous(false)">
                  <span><span class="choice-title">{{ 'signup.showName' | t }}</span>
                    <span class="muted small">{{ 'signup.showNameText' | t }}</span></span>
                </label>
                <label class="choice" [class.chosen]="anonymous()">
                  <input type="radio" name="show" [checked]="anonymous()" (change)="setAnonymous(true)">
                  <span><span class="choice-title">{{ 'signup.stayAnonymous' | t }}</span>
                    <span class="muted small">{{ 'signup.stayAnonymousText' | t }}</span></span>
                </label>
                @if (anonymous()) {
                  <label>{{ 'signup.nicknamePick' | t }}
                    <input formControlName="nickname" maxlength="40" [placeholder]="'ref.nicknamePlaceholder' | t">
                    <span class="muted small">{{ 'ref.nicknameHint' | t }}</span>
                  </label>
                  @if (suggestions().length) {
                    <div class="chips">
                      @for (s of suggestions(); track s) {
                        <button type="button" class="secondary small" (click)="form.controls.nickname.setValue(s)">{{ s }}</button>
                      }
                    </div>
                  }
                }
              }
              <button type="submit" [disabled]="busy()">{{ 'signup.create' | t }}</button>
              @if (signUpAs() === 'REFERRER') { <span class="muted small">{{ 'signup.codeNext' | t }}</span> }
            </form>
          }
        }
      </section>
    </main>`,
})
export class RegisterComponent {
  private auth = inject(AuthService);
  private api = inject(Api);
  private router = inject(Router);
  private i18n = inject(I18n);
  g = inject(GoogleSignIn);

  signUpAs = signal<SignUpAs | null>(inject(ActivatedRoute).snapshot.queryParamMap.get('role') === 'REFERRER' ? 'REFERRER' : null);
  step = signal<'role' | 'google' | 'details'>('role');
  anonymous = signal(false);
  suggestions = signal<string[]>([]);
  /** Where a referrer works: a company picked from the search (with id) or a new name. */
  company: CompanyChoice | null = null;
  busy = signal(false);
  error = signal('');
  form = inject(FormBuilder).nonNullable.group({
    fullName: ['', Validators.required],
    linkedinUrl: ['', Validators.required],
    roleTitle: [''],
    showRoleTitle: [true],
    nickname: [''],
  });

  constructor() {
    const p = this.g.pending();
    if (p?.name) this.form.controls.fullName.setValue(p.name);
  }

  /** After choosing: Google first (unless Google already said who you are), then the details page. */
  next() {
    const referrer = this.signUpAs() === 'REFERRER';
    const role = this.form.controls.roleTitle;
    role.setValidators(referrer ? Validators.required : null);
    role.updateValueAndValidity();
    this.step.set(this.g.pending() ? 'details' : 'google');
  }

  setAnonymous(on: boolean) {
    this.anonymous.set(on);
    const nick = this.form.controls.nickname;
    nick.setValidators(on ? [Validators.required, Validators.minLength(3), Validators.maxLength(40)] : null);
    nick.updateValueAndValidity();
    if (on && !this.suggestions().length) {
      this.api.nicknameSuggestions().subscribe({ next: s => this.suggestions.set(s), error: () => {} });
    }
  }

  /** Google said who you are. A known account signs straight in; a new one fills in the details page. */
  google(idToken: string) {
    this.busy.set(true);
    this.error.set('');
    this.g.signIn(idToken).subscribe({
      next: () => this.busy.set(false),
      error: e => {
        if (e?.error?.code === 'GOOGLE_SIGNUP_REQUIRED') {
          const name = this.g.pending()?.name;
          if (name && !this.form.controls.fullName.value) this.form.controls.fullName.setValue(name);
          this.step.set('details');
        } else {
          this.error.set(this.i18n.error(e));
        }
        this.busy.set(false);
      },
    });
  }

  cancelGoogle() {
    this.g.pending.set(null);
    this.step.set('role');
  }

  submit() {
    const referrer0 = this.signUpAs() === 'REFERRER';
    // checked on submit (a disabled button would ignore a quick click or Enter)
    if (this.form.invalid || (referrer0 && !this.company)) {
      this.form.markAllAsTouched();
      this.error.set(this.i18n.t(referrer0 && !this.company ? 'err.COMPANY_REQUIRED' : 'common.fixForm'));
      return;
    }
    const pending = this.g.pending();
    if (!pending) { this.step.set('google'); return; }
    this.busy.set(true);
    this.error.set('');
    const v = this.form.getRawValue();
    const referrer = this.signUpAs() === 'REFERRER';
    this.auth.google({
      idToken: pending.idToken,
      role: this.signUpAs()!,
      fullName: v.fullName.trim(),
      linkedinUrl: v.linkedinUrl.trim(),
      ...(referrer ? {
        companyId: this.company?.id, companyName: this.company?.id ? undefined : this.company?.name,
        roleTitle: v.roleTitle.trim(), showRoleTitle: v.showRoleTitle,
        anonymous: this.anonymous(), nickname: this.anonymous() ? v.nickname.trim() : undefined,
      } : {}),
    }).subscribe({
      // referrers see their company code next; job seekers start by adding a CV link
      next: (t: { user: Me }) => {
        this.g.pending.set(null);
        // referrers go to their company code; job seekers first pick their line of work, then add a CV link
        this.router.navigateByUrl(referrer ? '/referrer/verification' : '/welcome/fields?next=' + encodeURIComponent('/candidate/profile?welcome=1'));
        void t;
      },
      error: e => { this.error.set(this.i18n.error(e)); this.busy.set(false); },
    });
  }
}
