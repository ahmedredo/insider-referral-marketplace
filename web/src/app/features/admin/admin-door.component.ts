import { Component, OnInit, inject, input, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { Router } from '@angular/router';
import { AdminIconComponent } from './admin-icon.component';
import { Api } from '../../core/api.service';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { GoogleButtonComponent } from '../auth/google-sign-in';

/**
 * The private admin sign-in: /<key>, where the key is the server's ADMIN_ENTRY_KEY. Any other address of that shape
 * is an unknown page and goes home, exactly like every unknown address, so nobody can tell this page exists. The
 * public sign-in refuses admin accounts; here only admins get in (Google, or the emergency username + password).
 */
@Component({
  selector: 'app-admin-door',
  standalone: true,
  imports: [AdminIconComponent, ReactiveFormsModule, TranslatePipe, GoogleButtonComponent],
  styles: [`
    :host { display: grid; place-items: center; min-height: calc(100vh - 140px); padding: 1.5rem; }
    .door { width: min(440px, 100%); min-width: 0; box-shadow: var(--shadow); display: flex; flex-direction: column; gap: 1.1rem; padding: clamp(1.2rem, 4vw, 2.3rem); }
    .badge-lock { width: 3rem; height: 3rem; border-radius: 14px; display: grid; place-items: center; font-size: 1.4rem;
      background: var(--brand-soft); color: var(--brand-soft-ink); }
    h1 { margin: 0; font-size: 1.45rem; }
    .or { display: flex; align-items: center; gap: .6rem; color: var(--muted); font-size: .8rem; }
    .or::before, .or::after { content: ''; flex: 1; height: 1px; background: var(--line); }
  `],
  template: `
    @if (open()) {
      <section class="card door">
        <div class="badge-lock" aria-hidden="true"><app-admin-icon name="shield" /></div>
        <div>
          <h1>{{ 'door.title' | t }}</h1>
          <p class="muted small" style="margin:.3rem 0 0">{{ 'door.text' | t }}</p>
        </div>
        @if (error()) { <div class="notice bad" role="alert">{{ error() }}</div> }
        <app-google-button (credential)="google($event)" />
        @if (!showPassword()) {
          <button type="button" class="link small" style="align-self:flex-start" (click)="showPassword.set(true)">{{ 'door.usePassword' | t }}</button>
        } @else {
          <div class="or">{{ 'door.or' | t }}</div>
          <form class="stack" [formGroup]="form" (ngSubmit)="password()">
            <label>{{ 'auth.username' | t }}
              <input formControlName="username" autocomplete="username" autocapitalize="none" spellcheck="false" dir="ltr">
            </label>
            <label>{{ 'auth.password' | t }} <input type="password" formControlName="password" autocomplete="current-password"></label>
            <button type="submit" [disabled]="form.invalid || busy()">{{ 'nav.login' | t }}</button>
          </form>
        }
      </section>
    }`,
})
export class AdminDoorComponent implements OnInit {
  key = input.required<string>();
  private api = inject(Api);
  private auth = inject(AuthService);
  private router = inject(Router);
  private i18n = inject(I18n);
  open = signal(false);
  busy = signal(false);
  error = signal('');
  showPassword = signal(false);
  form = inject(FormBuilder).nonNullable.group({ username: ['', Validators.required], password: ['', Validators.required] });

  ngOnInit() {
    const me = this.auth.user();
    // signed in: admins go to their area, anyone else gets the usual "unknown page" (home)
    if (me) { this.router.navigateByUrl(me.role === 'ADMIN' ? '/admin' : '/', { replaceUrl: true }); return; }
    this.api.adminEntry(this.key()).subscribe({
      next: () => this.open.set(true),
      error: () => this.router.navigateByUrl('/', { replaceUrl: true }),
    });
  }

  google(idToken: string) {
    this.run(this.auth.adminGoogle(this.key(), idToken));
  }

  password() {
    if (this.form.invalid) return;
    const { username, password } = this.form.getRawValue();
    this.run(this.auth.adminLogin(this.key(), username.trim(), password));
  }

  private run(call: ReturnType<AuthService['adminLogin']>) {
    this.busy.set(true);
    this.error.set('');
    call.subscribe({
      next: () => this.router.navigateByUrl('/admin', { replaceUrl: true }),
      error: e => { this.busy.set(false); this.error.set(this.i18n.error(e)); },
    });
  }
}
