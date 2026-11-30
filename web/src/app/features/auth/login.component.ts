import { Component, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { GoogleButtonComponent, GoogleSignIn } from './google-sign-in';

@Component({
  selector: 'app-login',
  standalone: true,
  imports: [ReactiveFormsModule, RouterLink, TranslatePipe, GoogleButtonComponent],
  template: `
    <main class="container narrow">
      <form class="card stack" [formGroup]="form" (ngSubmit)="submit()">
        <h1>{{ 'auth.loginTitle' | t }}</h1>
        @if (error()) { <div class="notice bad">{{ error() }}</div> }
        <label>{{ 'auth.username' | t }}
          <input formControlName="username" autocomplete="username" autocapitalize="none" spellcheck="false" dir="ltr">
        </label>
        <label>{{ 'auth.password' | t }} <input type="password" formControlName="password" autocomplete="current-password"></label>
        <button type="submit" [disabled]="form.invalid || busy()">{{ 'nav.login' | t }}</button>
        <app-google-button (credential)="google($event)" />
        <p class="muted small">{{ 'auth.noAccount' | t }} <a routerLink="/register">{{ 'nav.register' | t }}</a></p>
      </form>
    </main>`,
})
export class LoginComponent {
  private auth = inject(AuthService);
  private router = inject(Router);
  private i18n = inject(I18n);
  busy = signal(false);
  error = signal('');
  form = inject(FormBuilder).nonNullable.group({
    username: ['', Validators.required],
    password: ['', Validators.required],
  });

  private googleSignIn = inject(GoogleSignIn);

  google(idToken: string) {
    this.busy.set(true);
    this.error.set('');
    this.googleSignIn.signIn(idToken).subscribe({
      error: e => { if (e?.error?.code !== 'GOOGLE_SIGNUP_REQUIRED') this.error.set(this.i18n.error(e)); this.busy.set(false); },
    });
  }

  submit() {
    this.busy.set(true);
    this.error.set('');
    const { username, password } = this.form.getRawValue();
    this.auth.login(username.trim(), password).subscribe({
      next: t => this.router.navigateByUrl(this.auth.homeFor(t.user)),
      error: e => { this.error.set(this.i18n.error(e)); this.busy.set(false); },
    });
  }
}
