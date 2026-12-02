import { Component, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { AuthService } from '../../core/auth.service';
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
        <p class="muted small">{{ 'setup.registerHint' | t }}</p>
        @if (error()) { <div class="notice bad">{{ error() }}</div> }
        @if (g.pending(); as p) {
          <div class="notice">{{ 'auth.googleFinish' | t: { email: p.email ?? '' } }}
            <button type="button" class="link" (click)="cancelGoogle()">{{ 'auth.googleCancel' | t }}</button></div>
        }

        <fieldset class="stack" style="border:0;padding:0;margin:0">
          <legend style="font-weight:600;margin-bottom:.3rem">{{ 'auth.iAm' | t }}</legend>
          <label class="inline"><input type="radio" formControlName="role" value="CANDIDATE"> {{ 'auth.roleCandidate' | t }}</label>
          <label class="inline"><input type="radio" formControlName="role" value="REFERRER"> {{ 'auth.roleReferrer' | t }}</label>
          <label class="inline"><input type="radio" formControlName="role" value="BOTH"> {{ 'auth.roleBoth' | t }}</label>
          <span class="muted small">{{ 'auth.bothRolesHint' | t }}</span>
        </fieldset>

        <label>{{ 'auth.fullName' | t }} <input formControlName="fullName" autocomplete="name"></label>
        @if (!g.pending()) {
          <label>{{ 'auth.email' | t }} <input type="email" formControlName="email" autocomplete="email" dir="ltr"></label>
          <label>{{ 'auth.password' | t }} <input type="password" formControlName="password" autocomplete="new-password" minlength="8"></label>
        }
        <button type="submit" [disabled]="busy()">{{ 'nav.register' | t }}</button>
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
    role: [(inject(ActivatedRoute).snapshot.queryParamMap.get('role') === 'REFERRER' ? 'REFERRER' : 'CANDIDATE') as 'CANDIDATE' | 'REFERRER' | 'BOTH'],
    fullName: ['', Validators.required],
    email: ['', [Validators.required, Validators.email]],
    password: ['', [Validators.required, Validators.minLength(8)]],
  });

  constructor() {
    const p = this.g.pending();
    if (p) this.useGoogle(p.name);
  }

  /** Google gives us the email and proves it, so no email/password fields. */
  private useGoogle(name?: string) {
    this.form.controls.email.disable();
    this.form.controls.password.disable();
    if (name && !this.form.controls.fullName.value) this.form.controls.fullName.setValue(name);
  }

  cancelGoogle() {
    this.g.pending.set(null);
    this.form.controls.email.enable();
    this.form.controls.password.enable();
  }

  google(idToken: string) {
    this.busy.set(true);
    this.error.set('');
    this.g.signIn(idToken).subscribe({
      error: e => {
        if (e?.error?.code === 'GOOGLE_SIGNUP_REQUIRED') this.useGoogle(this.g.pending()?.name);
        else this.error.set(this.i18n.error(e));
        this.busy.set(false);
      },
    });
  }

  submit() {
    if (this.form.invalid) { this.form.markAllAsTouched(); this.error.set(this.i18n.t('common.fixForm')); return; }
    this.busy.set(true);
    this.error.set('');
    const v = this.form.getRawValue();
    const pending = this.g.pending();
    // "both": start as a job seeker and get the referrer role too
    const role = v.role === 'BOTH' ? 'CANDIDATE' : v.role;
    const bothRoles = v.role === 'BOTH';
    const done = {
      // step 1 done: the account page shows both steps (email, LinkedIn), each with its own status
      next: () => {
        this.g.pending.set(null);
        this.router.navigateByUrl('/account?welcome=1');
      },
      error: (e: unknown) => { this.error.set(this.i18n.error(e)); this.busy.set(false); },
    };
    if (pending) {
      this.auth.google({ idToken: pending.idToken, role, bothRoles, fullName: v.fullName }).subscribe(done);
    } else {
      this.auth.register({ ...v, role, bothRoles }).subscribe(done);
    }
  }
}
