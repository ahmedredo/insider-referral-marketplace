import { Component, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { AuthService } from '../../core/auth.service';
import { Me } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { GoogleButtonComponent, GoogleSignIn } from './google-sign-in';

@Component({
  selector: 'app-register',
  standalone: true,
  imports: [ReactiveFormsModule, RouterLink, TranslatePipe, GoogleButtonComponent],
  template: `
    <main class="container narrow">
      <form class="card stack" [formGroup]="form" (ngSubmit)="submit()">
        <h1>{{ 'auth.registerTitle' | t }}</h1>
        @if (error()) { <div class="notice bad">{{ error() }}</div> }
        @if (g.pending(); as p) {
          <div class="notice">{{ 'auth.googleFinish' | t: { email: p.email ?? '' } }}
            <button type="button" class="link" (click)="cancelGoogle()">{{ 'auth.googleCancel' | t }}</button></div>
        }

        <fieldset class="stack" style="border:0;padding:0;margin:0">
          <legend style="font-weight:600;margin-bottom:.3rem">{{ 'auth.iAm' | t }}</legend>
          <label class="inline"><input type="radio" formControlName="role" value="CANDIDATE"> {{ 'auth.roleCandidate' | t }}</label>
          <label class="inline"><input type="radio" formControlName="role" value="REFERRER"> {{ 'auth.roleReferrer' | t }}</label>
          <span class="muted small">{{ 'auth.bothRolesHint' | t }}</span>
        </fieldset>

        <label>{{ 'auth.fullName' | t }} <input formControlName="fullName" autocomplete="name"></label>
        <label>{{ 'auth.username' | t }}
          <input formControlName="username" autocomplete="username" autocapitalize="none" spellcheck="false" dir="ltr" maxlength="30">
          <span class="muted small">{{ 'auth.usernameHint' | t }}</span>
        </label>
        @if (!g.pending()) {
          <label>{{ 'auth.password' | t }} <input type="password" formControlName="password" autocomplete="new-password" minlength="8"></label>
        }
        <label>{{ 'auth.linkedin' | t }}
          <input type="url" formControlName="linkedinUrl" placeholder="https://www.linkedin.com/in/your-name" dir="ltr">
        </label>
        <button type="submit" [disabled]="form.invalid || busy()">{{ 'nav.register' | t }}</button>
        @if (!g.pending()) { <app-google-button (credential)="google($event)" /> }
        <p class="muted small">{{ 'auth.haveAccount' | t }} <a routerLink="/login">{{ 'nav.login' | t }}</a></p>
      </form>
    </main>`,
})
export class RegisterComponent {
  private auth = inject(AuthService);
  private router = inject(Router);
  private i18n = inject(I18n);
  g = inject(GoogleSignIn);
  busy = signal(false);
  error = signal('');
  form = inject(FormBuilder).nonNullable.group({
    role: [(inject(ActivatedRoute).snapshot.queryParamMap.get('role') === 'REFERRER' ? 'REFERRER' : 'CANDIDATE') as 'CANDIDATE' | 'REFERRER'],
    fullName: ['', Validators.required],
    // same rule as the server (Normalizers.validUsername); case doesn't matter
    username: ['', [Validators.required, Validators.pattern(USERNAME)]],
    password: ['', [Validators.required, Validators.minLength(8)]],
    linkedinUrl: ['', Validators.required],
  });

  constructor() {
    const p = this.g.pending();
    if (p) this.useGoogle(p.name, p.email);
  }

  /** Google proves who the user is, so no password; they still pick a username (suggested from the Google email). */
  private useGoogle(name?: string, email?: string) {
    this.form.controls.password.disable();
    if (name && !this.form.controls.fullName.value) this.form.controls.fullName.setValue(name);
    if (!this.form.controls.username.value) this.form.controls.username.setValue(suggestUsername(email));
  }

  cancelGoogle() {
    this.g.pending.set(null);
    this.form.controls.password.enable();
  }

  google(idToken: string) {
    this.busy.set(true);
    this.error.set('');
    this.g.signIn(idToken).subscribe({
      error: e => {
        if (e?.error?.code === 'GOOGLE_SIGNUP_REQUIRED') this.useGoogle(this.g.pending()?.name, this.g.pending()?.email);
        else this.error.set(this.i18n.error(e));
        this.busy.set(false);
      },
    });
  }

  submit() {
    this.busy.set(true);
    this.error.set('');
    const v = this.form.getRawValue();
    const pending = this.g.pending();
    const done = {
      next: (t: { user: Me }) => { this.g.pending.set(null); this.router.navigateByUrl(this.auth.homeFor(t.user)); },
      error: (e: unknown) => { this.error.set(this.i18n.error(e)); this.busy.set(false); },
    };
    const username = v.username.trim().toLowerCase();
    if (pending) {
      this.auth.google({ idToken: pending.idToken, role: v.role, username, fullName: v.fullName, linkedinUrl: v.linkedinUrl,
        locale: this.i18n.lang() }).subscribe(done);
    } else {
      this.auth.register({ ...v, username, locale: this.i18n.lang() }).subscribe(done);
    }
  }
}

/** 3-30 of letters, digits, "." and "_", not starting or ending with "." (the server lowercases it). */
export const USERNAME = /^[A-Za-z0-9_][A-Za-z0-9._]{1,28}[A-Za-z0-9_]$/;

/** "Sara.Ali+jobs@gmail.com" -> "sara.alijobs": a starting point the user can change. */
export function suggestUsername(email?: string): string {
  const base = (email ?? '').split('@')[0].toLowerCase().replace(/[^a-z0-9._]/g, '').replace(/^\.+|\.+$/g, '').slice(0, 30);
  return USERNAME.test(base) ? base : '';
}
