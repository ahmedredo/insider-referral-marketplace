import { Injectable, computed, inject, signal } from '@angular/core';
import { Router } from '@angular/router';
import { Observable, finalize, firstValueFrom, map, shareReplay, tap } from 'rxjs';
import { Api } from './api.service';
import { GoogleAuthRequest, Me, RegisterRequest, Role, TokenResponse } from './api.models';

/** Only the (non-secret) profile is kept in storage, so the UI knows who is signed in after a reload. */
const USER = 'ir.user';

/**
 * Session handling for the browser:
 * - the access token (15 min) lives only in memory;
 * - the refresh token is an HttpOnly cookie set by the server — JavaScript never sees it;
 * - after a reload the first API call gets a 401, the interceptor calls /auth/refresh (cookie) and retries.
 */
@Injectable({ providedIn: 'root' })
export class AuthService {
  private api = inject(Api);
  private router = inject(Router);

  readonly user = signal<Me | null>(readUser());
  readonly loggedIn = computed(() => this.user() !== null);
  readonly role = computed<Role | null>(() => this.user()?.role ?? null);

  private token: string | null = null;
  private refreshing$: Observable<string> | null = null;

  get accessToken(): string | null { return this.token; }

  login(username: string, password: string) { return this.api.login(username, password).pipe(tap(t => this.store(t))); }
  adminLogin(key: string, username: string, password: string) { return this.api.adminLogin(key, username, password).pipe(tap(t => this.store(t))); }
  adminGoogle(key: string, idToken: string) { return this.api.adminGoogle(key, idToken).pipe(tap(t => this.store(t))); }
  register(body: RegisterRequest) { return this.api.register(body).pipe(tap(t => this.store(t))); }
  /** Act as the other role (adding it on first use); the server returns tokens for that role. */
  switchRole(role: Role) { return this.api.switchRole(role).pipe(tap(t => this.store(t))); }

  /** Whether the account holds a role (users stored by older versions only know their one role). */
  holds(role: Role, me: Me | null = this.user()): boolean {
    return !!me && (me.roles ?? [me.role]).includes(role);
  }

  google(body: GoogleAuthRequest) { return this.api.google(body).pipe(tap(t => this.store(t))); }

  setUser(me: Me) {
    this.user.set(me);
    localStorage.setItem(USER, JSON.stringify(me));
  }

  /** Single in-flight refresh shared by every request that hit a 401. */
  refresh(): Observable<string> {
    this.refreshing$ ??= this.api.refresh().pipe(
      tap(t => this.store(t)),
      map(t => t.accessToken),
      finalize(() => (this.refreshing$ = null)),
      shareReplay(1),
    );
    return this.refreshing$;
  }

  /** A usable access token, refreshing through the cookie if we don't hold one (e.g. right after a reload). */
  async ensureToken(): Promise<string | null> {
    if (this.token) return this.token;
    if (!this.loggedIn()) return null;
    try {
      return await firstValueFrom(this.refresh());
    } catch {
      return null;
    }
  }

  /** Always fetches a new access token (used when reconnecting long-lived connections). */
  async freshToken(): Promise<string | null> {
    if (!this.loggedIn()) return null;
    try {
      return await firstValueFrom(this.refresh());
    } catch {
      return null;
    }
  }

  logout(callServer = true) {
    if (callServer) this.api.logout().subscribe({ error: () => {} });
    this.token = null;
    localStorage.removeItem(USER);
    localStorage.removeItem('ir.access');   // left over from older versions
    localStorage.removeItem('ir.refresh');
    this.user.set(null);
    // back to the public home (the download page): nothing points to the private admin sign-in
    this.router.navigateByUrl('/');
  }

  /** Where a signed-in person belongs on the website: admins in the admin area, everyone else on the download page. */
  homeFor(me: Me | null = this.user()): string {
    return me?.role === 'ADMIN' ? '/admin' : '/';
  }

  private store(t: TokenResponse) {
    this.token = t.accessToken;
    this.setUser(t.user);
  }
}

function readUser(): Me | null {
  try {
    const raw = localStorage.getItem(USER);
    return raw ? (JSON.parse(raw) as Me) : null;
  } catch {
    return null;
  }
}

