import { AfterViewInit, Component, ElementRef, Injectable, NgZone, ViewChild, inject, input, output, signal } from '@angular/core';
import { HttpErrorResponse } from '@angular/common/http';
import { Router } from '@angular/router';
import { Observable, tap } from 'rxjs';
import { Api } from '../../core/api.service';
import { TokenResponse } from '../../core/api.models';
import { AuthService } from '../../core/auth.service';
import { TranslatePipe } from '../../core/i18n/i18n.service';

/* Google Identity Services (https://accounts.google.com/gsi/client), only the parts we use. */
interface Gis {
  accounts: { id: {
    initialize(o: { client_id: string; callback: (r: { credential: string }) => void; ux_mode?: string }): void;
    renderButton(el: HTMLElement, o: Record<string, unknown>): void;
  } };
}
declare global { interface Window { google?: Gis } }

let script: Promise<void> | null = null;
function loadGis(): Promise<void> {
  script ??= new Promise((resolve, reject) => {
    const s = document.createElement('script');
    s.src = 'https://accounts.google.com/gsi/client';
    s.async = true;
    s.onload = () => resolve();
    s.onerror = () => { script = null; reject(new Error('gsi')); };
    document.head.appendChild(s);
  });
  return script;
}

/** Reads name and email from a Google ID token to prefill the sign-up form (the server verifies it). */
export function googleClaims(idToken: string): { email?: string; name?: string } {
  try {
    const b64 = idToken.split('.')[1].replace(/-/g, '+').replace(/_/g, '/');
    const bytes = Uint8Array.from(atob(b64), c => c.charCodeAt(0));
    return JSON.parse(new TextDecoder().decode(bytes));
  } catch {
    return {};
  }
}

/**
 * Holds a Google ID token between "this Google account is new" and the sign-up form being sent.
 * Memory only: the token is short-lived and never stored.
 */
@Injectable({ providedIn: 'root' })
export class GoogleSignIn {
  private auth = inject(AuthService);
  private router = inject(Router);
  readonly pending = signal<{ idToken: string; email?: string; name?: string } | null>(null);

  /** Signs in; a new Google account is sent to the register form to pick a role (LinkedIn is a later, separate step). */
  signIn(idToken: string): Observable<TokenResponse> {
    return this.auth.google({ idToken }).pipe(tap({
      next: t => { this.pending.set(null); this.router.navigateByUrl(this.auth.homeFor(t.user)); },
      error: e => {
        if (e instanceof HttpErrorResponse && e.error?.code === 'GOOGLE_SIGNUP_REQUIRED') {
          this.pending.set({ idToken, ...googleClaims(idToken) });
          this.router.navigateByUrl('/register');
        }
      },
    }));
  }
}

/** "Continue with Google" button; hidden when the server has no Google client id configured. */
@Component({
  selector: 'app-google-button',
  standalone: true,
  imports: [TranslatePipe],
  styles: [`
    .or { display: flex; align-items: center; gap: .6rem; color: var(--muted); font-size: .85rem; }
    .or::before, .or::after { content: ''; flex: 1; border-top: 1px solid var(--line); }
    .host { display: flex; justify-content: center; min-height: 44px; }
  `],
  template: `
    <div class="stack" [style.display]="ready() ? null : 'none'">
      @if (hint()) { <span class="muted small">{{ hint() }}</span> } @else { <div class="or">{{ 'auth.or' | t }}</div> }
      <div class="host" #host></div>
    </div>`,
})
export class GoogleButtonComponent implements AfterViewInit {
  @ViewChild('host') host!: ElementRef<HTMLDivElement>;
  /** Emits the Google ID token after the user picks an account. */
  credential = output<string>();
  /** Text above the button instead of the "or" divider (shown only when the button is). */
  hint = input('');
  ready = signal(false);

  private api = inject(Api);
  private zone = inject(NgZone);

  ngAfterViewInit() {
    this.api.googleConfig().subscribe({
      next: ({ clientId }) => {
        if (!clientId) return;
        loadGis().then(() => {
          const g = window.google!;
          g.accounts.id.initialize({
            client_id: clientId,
            ux_mode: 'popup',
            callback: r => this.zone.run(() => this.credential.emit(r.credential)),
          });
          g.accounts.id.renderButton(this.host.nativeElement, {
            theme: 'outline', size: 'large', shape: 'pill', text: 'continue_with', width: 300,
            locale: 'en',
          });
          this.ready.set(true);
        }).catch(() => {});
      },
      error: () => {},
    });
  }
}
