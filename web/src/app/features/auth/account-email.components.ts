import { Component, OnInit, inject, signal } from '@angular/core';
import { AbstractControl, FormBuilder, ReactiveFormsModule, ValidationErrors, Validators } from '@angular/forms';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast } from '../../shared/shared';

/** The two new-password fields must match. */
const sameAsPassword = (g: AbstractControl): ValidationErrors | null =>
  g.get('password')?.value === g.get('confirm')?.value ? null : { mismatch: true };

/** "Forgot password?": we email a link (the answer is the same whether or not the email has an account). */
@Component({
  selector: 'app-forgot-password',
  standalone: true,
  imports: [ReactiveFormsModule, TranslatePipe],
  template: `
    <main class="container narrow">
      <form class="card stack" [formGroup]="form" (ngSubmit)="submit()">
        <h1>{{ 'pw.forgotTitle' | t }}</h1>
        @if (sent()) {
          <div class="notice good" role="status">{{ 'pw.forgotSent' | t: { email: form.value.email } }}</div>
          <p class="muted small">{{ 'pw.forgotSpam' | t }}</p>
        } @else {
          <p class="muted small">{{ 'pw.forgotText' | t }}</p>
          @if (error()) { <div class="notice bad">{{ error() }}</div> }
          <label>{{ 'auth.email' | t }} <input type="email" formControlName="email" autocomplete="email" dir="ltr"></label>
          <button type="submit" [disabled]="busy()">{{ 'pw.sendLink' | t }}</button>
        }
      </form>
    </main>`,
})
export class ForgotPasswordComponent {
  private api = inject(Api);
  private i18n = inject(I18n);
  busy = signal(false);
  sent = signal(false);
  error = signal('');
  form = inject(FormBuilder).nonNullable.group({ email: ['', [Validators.required, Validators.email]] });

  submit() {
    if (this.form.invalid) { this.form.markAllAsTouched(); this.error.set(this.i18n.t('common.fixForm')); return; }
    this.busy.set(true);
    this.error.set('');
    this.api.forgotPassword(this.form.getRawValue().email.trim()).subscribe({
      next: () => { this.busy.set(false); this.sent.set(true); },
      error: e => { this.busy.set(false); this.error.set(this.i18n.error(e)); },
    });
  }
}

/** Opened from the emailed link: choose a new password. */
@Component({
  selector: 'app-reset-password',
  standalone: true,
  imports: [ReactiveFormsModule, RouterLink, TranslatePipe],
  template: `
    <main class="container narrow">
      <form class="card stack" [formGroup]="form" (ngSubmit)="submit()">
        <h1>{{ 'pw.resetTitle' | t }}</h1>
        @if (!token) {
          <div class="notice bad">{{ 'err.INVALID_TOKEN' | t }}</div>
          <a routerLink="/forgot-password">{{ 'pw.askNew' | t }}</a>
        } @else {
          @if (error()) {
            <div class="notice bad">{{ error() }}
              @if (expired()) { <a routerLink="/forgot-password">{{ 'pw.askNew' | t }}</a> }
            </div>
          }
          <label>{{ 'pw.new' | t }} <input type="password" formControlName="password" autocomplete="new-password" minlength="8"></label>
          <label>{{ 'pw.confirm' | t }} <input type="password" formControlName="confirm" autocomplete="new-password"></label>
          <span class="hint">{{ 'pw.rule' | t }}</span>
          <button type="submit" [disabled]="busy()">{{ 'pw.save' | t }}</button>
        }
      </form>
    </main>`,
})
export class ResetPasswordComponent {
  private api = inject(Api);
  private auth = inject(AuthService);
  private router = inject(Router);
  private toast = inject(Toast);
  private i18n = inject(I18n);
  token = inject(ActivatedRoute).snapshot.queryParamMap.get('token');
  busy = signal(false);
  error = signal('');
  expired = signal(false);
  form = inject(FormBuilder).nonNullable.group({
    password: ['', [Validators.required, Validators.minLength(8), Validators.maxLength(100)]],
    confirm: ['', Validators.required],
  }, { validators: sameAsPassword });

  submit() {
    if (this.form.invalid) {
      this.form.markAllAsTouched();
      this.error.set(this.i18n.t(this.form.hasError('mismatch') ? 'pw.mismatch' : 'pw.rule'));
      return;
    }
    this.busy.set(true);
    this.error.set('');
    this.api.resetPassword(this.token!, this.form.getRawValue().password).subscribe({
      next: () => {
        // every session was ended on the server: sign this browser out too and log in fresh
        if (this.auth.loggedIn()) this.auth.logout(false);
        this.toast.ok(this.i18n.t('pw.resetDone'));
        this.router.navigateByUrl('/');
      },
      error: e => {
        this.busy.set(false);
        this.expired.set(e?.error?.code === 'INVALID_TOKEN');
        this.error.set(this.i18n.error(e));
      },
    });
  }
}

/** Opened from the emailed link: confirms the address (no sign-in needed). */
@Component({
  selector: 'app-verify-email',
  standalone: true,
  imports: [RouterLink, TranslatePipe],
  template: `
    <main class="container narrow">
      <div class="card stack" style="text-align:center">
        @switch (state()) {
          @case ('working') { <p class="muted">{{ 'verifyEmail.working' | t }}</p> }
          @case ('done') {
            <span style="font-size:2rem" aria-hidden="true">✅</span>
            <h1>{{ 'verifyEmail.doneTitle' | t }}</h1>
            <p class="muted">{{ 'verifyEmail.doneText' | t }}</p>
            <a class="btn" [routerLink]="auth.homeFor()">{{ 'verifyEmail.continue' | t }}</a>
          }
          @case ('failed') {
            <span style="font-size:2rem" aria-hidden="true">⚠️</span>
            <h1>{{ 'verifyEmail.failedTitle' | t }}</h1>
            <p class="muted">{{ 'verifyEmail.failedText' | t }}</p>
            <a class="btn secondary" [routerLink]="auth.homeFor()">{{ 'verifyEmail.continue' | t }}</a>
          }
        }
      </div>
    </main>`,
})
export class VerifyEmailComponent implements OnInit {
  private api = inject(Api);
  auth = inject(AuthService);
  private token = inject(ActivatedRoute).snapshot.queryParamMap.get('token');
  state = signal<'working' | 'done' | 'failed'>('working');

  ngOnInit() {
    if (!this.token) { this.state.set('failed'); return; }
    this.api.verifyEmail(this.token).subscribe({
      next: () => {
        this.state.set('done');
        const me = this.auth.user();
        if (me) this.auth.setUser({ ...me, emailVerified: true });
      },
      error: () => this.state.set('failed'),
    });
  }
}

/** Account menu → change password (or set one, for accounts created with Google). */
@Component({
  selector: 'app-change-password',
  standalone: true,
  imports: [ReactiveFormsModule, RouterLink, TranslatePipe],
  template: `
    <main class="container narrow">
      <form class="card stack" [formGroup]="form" (ngSubmit)="submit()">
        <h1>{{ (hasPassword ? 'pw.changeTitle' : 'pw.setTitle') | t }}</h1>
        @if (error()) { <div class="notice bad">{{ error() }}</div> }
        @if (hasPassword) {
          <label>{{ 'pw.current' | t }} <input type="password" formControlName="current" autocomplete="current-password"></label>
          <p class="small" style="margin:0"><a routerLink="/forgot-password">{{ 'pw.forgotLink' | t }}</a></p>
        }
        <label>{{ 'pw.new' | t }} <input type="password" formControlName="password" autocomplete="new-password" minlength="8"></label>
        <label>{{ 'pw.confirm' | t }} <input type="password" formControlName="confirm" autocomplete="new-password"></label>
        <span class="hint">{{ 'pw.rule' | t }}</span>
        <button type="submit" [disabled]="busy()">{{ 'pw.save' | t }}</button>
      </form>
    </main>`,
})
export class ChangePasswordComponent {
  private api = inject(Api);
  private router = inject(Router);
  private auth = inject(AuthService);
  private toast = inject(Toast);
  private i18n = inject(I18n);
  hasPassword = this.auth.user()?.hasPassword !== false;
  busy = signal(false);
  error = signal('');
  form = inject(FormBuilder).nonNullable.group({
    current: ['', this.hasPassword ? Validators.required : []],
    password: ['', [Validators.required, Validators.minLength(8), Validators.maxLength(100)]],
    confirm: ['', Validators.required],
  }, { validators: sameAsPassword });

  submit() {
    if (this.form.invalid) {
      this.form.markAllAsTouched();
      this.error.set(this.i18n.t(this.form.hasError('mismatch') ? 'pw.mismatch' : 'common.fixForm'));
      return;
    }
    this.busy.set(true);
    this.error.set('');
    const v = this.form.getRawValue();
    this.api.changePassword(this.hasPassword ? v.current : null, v.password).subscribe({
      next: () => {
        const me = this.auth.user();
        if (me) this.auth.setUser({ ...me, hasPassword: true });
        this.toast.ok(this.i18n.t('pw.changed'));
        this.router.navigateByUrl(this.auth.homeFor());
      },
      error: e => { this.busy.set(false); this.error.set(this.i18n.error(e)); },
    });
  }
}
