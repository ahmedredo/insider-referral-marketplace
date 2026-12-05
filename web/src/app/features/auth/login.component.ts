import { Component, inject, signal } from '@angular/core';
import { RouterLink } from '@angular/router';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { GoogleButtonComponent, GoogleSignIn } from './google-sign-in';

/**
 * Sign in with Google. Admins don't sign in here: they have their own private sign-in page (AdminDoorComponent).
 */
@Component({
  selector: 'app-login',
  standalone: true,
  imports: [RouterLink, TranslatePipe, GoogleButtonComponent],
  template: `
    <main class="container narrow">
      <section class="card stack">
        <h1>{{ 'auth.loginTitle' | t }}</h1>
        @if (error()) { <div class="notice bad">{{ error() }}</div> }

        <p class="muted" style="margin:0">{{ 'auth.googleOnly' | t }}</p>
        <app-google-button (credential)="google($event)" />
        <p class="muted small">{{ 'auth.noAccount' | t }} <a routerLink="/register">{{ 'nav.register' | t }}</a></p>
      </section>
    </main>`,
})
export class LoginComponent {
  private i18n = inject(I18n);
  private googleSignIn = inject(GoogleSignIn);
  busy = signal(false);
  error = signal('');

  /** A known Google account signs in; a new one is sent to sign-up to choose what they want to do. */
  google(idToken: string) {
    this.busy.set(true);
    this.error.set('');
    this.googleSignIn.signIn(idToken).subscribe({
      error: e => { if (e?.error?.code !== 'GOOGLE_SIGNUP_REQUIRED') this.error.set(this.i18n.error(e)); this.busy.set(false); },
    });
  }
}
