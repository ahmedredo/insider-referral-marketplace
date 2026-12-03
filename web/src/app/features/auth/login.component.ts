import { Component, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { GoogleButtonComponent, GoogleSignIn } from './google-sign-in';

/**
 * Sign in with Google only (no passwords for job seekers and referrers). The platform's admins keep a
 * username + password, behind the small "Admin sign-in" link (/login?admin=1).
 */
@Component({
  selector: 'app-login',
  standalone: true,
  imports: [ReactiveFormsModule, RouterLink, TranslatePipe, GoogleButtonComponent],
  template: `
    <main class="container narrow">
      <section class="card stack">
        <h1>{{ 'auth.loginTitle' | t }}</h1>
        @if (error()) { <div class="notice bad">{{ error() }}</div> }

        @if (!admin()) {
          <p class="muted" style="margin:0">{{ 'auth.googleOnly' | t }}</p>
          <app-google-button (credential)="google($event)" />
          <p class="muted small">{{ 'auth.noAccount' | t }} <a routerLink="/register">{{ 'nav.register' | t }}</a></p>
          <button type="button" class="link small" style="align-self:flex-start" (click)="admin.set(true)">{{ 'auth.adminLogin' | t }}</button>
        } @else {
          <form class="stack" [formGroup]="form" (ngSubmit)="submit()">
            <label>{{ 'auth.username' | t }}
              <input formControlName="username" autocomplete="username" autocapitalize="none" spellcheck="false" dir="ltr">
            </label>
            <label>{{ 'auth.password' | t }} <input type="password" formControlName="password" autocomplete="current-password"></label>
            <button type="submit" [disabled]="form.invalid || busy()">{{ 'nav.login' | t }}</button>
          </form>
          <button type="button" class="link small" style="align-self:flex-start" (click)="admin.set(false)">{{ 'auth.backToGoogle' | t }}</button>
        }
      </section>
    </main>`,
})
export class LoginComponent {
  private auth = inject(AuthService);
  private router = inject(Router);
  private i18n = inject(I18n);
  private googleSignIn = inject(GoogleSignIn);
  admin = signal(inject(ActivatedRoute).snapshot.queryParamMap.get('admin') === '1');
  busy = signal(false);
  error = signal('');
  form = inject(FormBuilder).nonNullable.group({
    username: ['', Validators.required],
    password: ['', Validators.required],
  });

  /** A known Google account signs in; a new one is sent to sign-up to choose what they want to do. */
  google(idToken: string) {
    this.busy.set(true);
    this.error.set('');
    this.googleSignIn.signIn(idToken).subscribe({
      error: e => { if (e?.error?.code !== 'GOOGLE_SIGNUP_REQUIRED') this.error.set(this.i18n.error(e)); this.busy.set(false); },
    });
  }

  submit() {
    if (this.form.invalid) { this.form.markAllAsTouched(); this.error.set(this.i18n.t('common.fixForm')); return; }
    this.busy.set(true);
    this.error.set('');
    const { username, password } = this.form.getRawValue();
    this.auth.login(username.trim(), password).subscribe({
      next: t => this.router.navigateByUrl(this.auth.homeFor(t.user)),
      error: e => { this.error.set(this.i18n.error(e)); this.busy.set(false); },
    });
  }
}
