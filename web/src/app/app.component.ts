import { Component, DestroyRef, HostListener, computed, effect, inject, signal } from '@angular/core';
import { NgTemplateOutlet } from '@angular/common';
import { NavigationEnd, Router, RouterLink, RouterLinkActive, RouterOutlet } from '@angular/router';
import { debounceTime, filter, interval, merge, startWith, switchMap } from 'rxjs';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { Api } from './core/api.service';
import { AuthService } from './core/auth.service';
import { I18n, TranslatePipe } from './core/i18n/i18n.service';
import { ThemeService } from './core/theme.service';
import { AccountBannerComponent } from './features/common/account-banner.component';
import { ToastsComponent } from './shared/shared';
import { Realtime } from './core/realtime.service';

@Component({
  selector: 'app-root',
  standalone: true,
  imports: [RouterOutlet, RouterLink, RouterLinkActive, NgTemplateOutlet, TranslatePipe, ToastsComponent, AccountBannerComponent],
  styles: [`
    header {
      position: sticky; top: 0; z-index: 30;
      background: var(--header-bg); backdrop-filter: saturate(160%) blur(10px); -webkit-backdrop-filter: saturate(160%) blur(10px);
      border-block-end: 1px solid var(--line);
    }
    .bar { max-width: 1180px; margin-inline: auto; padding: .55rem 1rem; display: flex; align-items: center; gap: .75rem; min-height: 60px; }
    .logo { display: inline-flex; align-items: center; gap: .55rem; font-weight: 700; font-size: 1.02rem; color: var(--text); white-space: nowrap; }
    .logo:hover { text-decoration: none; }
    .mark {
      width: 30px; height: 30px; border-radius: 9px; display: grid; place-items: center;
      background: linear-gradient(135deg, var(--brand), var(--brand-hover)); color: var(--brand-ink); font-size: .85rem; font-weight: 800;
    }
    nav.main { display: flex; gap: .15rem; flex: 1; min-width: 0; overflow-x: auto; scrollbar-width: none; }
    nav.main::-webkit-scrollbar { display: none; }
    nav a {
      padding: .42rem .7rem; border-radius: 8px; color: var(--muted); font-weight: 600; font-size: .9rem; white-space: nowrap;
      transition: background-color .15s ease, color .15s ease;
    }
    nav a:hover { color: var(--text); background: var(--surface-2); text-decoration: none; }
    nav a.active { background: var(--brand-soft); color: var(--brand-soft-ink); }
    .tools { display: flex; align-items: center; gap: .25rem; margin-inline-start: auto; }
    .iconbtn {
      position: relative; width: 40px; height: 40px; min-height: 40px; padding: 0; border-radius: 10px;
      background: transparent; color: var(--muted); border: 1px solid transparent; display: inline-grid; place-items: center;
    }
    .iconbtn:hover:not(:disabled) { background: var(--surface-2); color: var(--text); text-decoration: none; }
    .iconbtn.active { color: var(--brand); background: var(--brand-soft); }
    .iconbtn svg { width: 20px; height: 20px; }
    .count {
      position: absolute; top: 3px; inset-inline-end: 2px; min-width: 18px; height: 18px; padding: 0 5px; border-radius: 999px;
      background: var(--bad); color: #fff; font-size: .68rem; font-weight: 700; display: grid; place-items: center;
      box-shadow: 0 0 0 2px var(--surface);
    }
    .pill {
      display: inline-grid; place-items: center; min-width: 18px; height: 18px; padding: 0 5px; margin-inline-start: .35rem;
      border-radius: 999px; background: var(--brand); color: var(--brand-ink); font-size: .68rem; font-weight: 700; vertical-align: 1px;
    }
    .account { position: relative; }
    .me {
      width: 36px; height: 36px; min-height: 36px; padding: 0; border-radius: 50%; margin-inline-start: .25rem;
      background: var(--brand-soft); color: var(--brand-soft-ink); font-weight: 700; border: 1px solid var(--line);
    }
    .me:hover:not(:disabled) { background: var(--brand-soft); filter: brightness(1.05); }
    .menu {
      position: absolute; inset-inline-end: 0; top: calc(100% + 8px); min-width: 240px; z-index: 40;
      background: var(--surface); border: 1px solid var(--line); border-radius: var(--radius); box-shadow: var(--shadow-lg);
      padding: .4rem; display: flex; flex-direction: column; animation: pop .14s ease-out;
    }
    .menu .who { padding: .55rem .7rem .65rem; border-block-end: 1px solid var(--line); margin-bottom: .3rem; }
    .menu .who strong { display: block; font-size: .9rem; overflow: hidden; text-overflow: ellipsis; }
    .menu a, .menu button {
      justify-content: flex-start; background: transparent; color: var(--text); border: 0; font-weight: 500;
      padding: .55rem .7rem; border-radius: 8px; min-height: 0; width: 100%; font-size: .9rem;
    }
    .menu a:hover, .menu button:hover:not(:disabled) { background: var(--surface-2); text-decoration: none; }
    .menu .danger-item { color: var(--bad); }
    .guest { display: flex; align-items: center; gap: .5rem; }
    .burger { display: none; }
    .drawer { display: none; }
    @keyframes pop { from { opacity: 0; transform: translateY(-4px); } to { opacity: 1; transform: none; } }

    @media (max-width: 960px) {
      nav.main { display: none; }
      .burger { display: inline-grid; }
      .drawer {
        display: block; max-width: 1180px; margin-inline: auto; padding: .25rem 1rem 1rem;
        border-block-start: 1px solid var(--line); animation: pop .14s ease-out;
      }
      .drawer nav { display: grid; grid-template-columns: 1fr 1fr; gap: .25rem; }
      .drawer nav a { padding: .65rem .75rem; }
    }
    @media (max-width: 480px) {
      .logo .name { display: none; }
      .guest .login { display: none; }
    }
  `],
  template: `
    <a class="sr-only" href="#content">{{ 'a11y.skip' | t }}</a>
    <header>
      <div class="bar">
        @if (auth.loggedIn()) {
          <button class="iconbtn burger" (click)="menuOpen.set(!menuOpen())" [attr.aria-expanded]="menuOpen()"
                  [attr.aria-label]="'nav.menu' | t">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M4 7h16M4 12h16M4 17h16"/></svg>
          </button>
        }
        <a class="logo" routerLink="/" [attr.aria-label]="'app.name' | t"><span class="mark">IR</span><span class="name">{{ 'app.name' | t }}</span></a>

        <nav class="main" [attr.aria-label]="'nav.menu' | t">
          <ng-container *ngTemplateOutlet="links" />
        </nav>

        <div class="tools">
          @if (auth.loggedIn()) {
            <!-- everyone, admins too: they hear about accounts, checks, reports and payments waiting -->
            <a class="iconbtn" routerLink="/notifications" routerLinkActive="active" [attr.aria-label]="'nav.notifications' | t" [title]="'nav.notifications' | t">
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M18 8a6 6 0 1 0-12 0c0 7-3 9-3 9h18s-3-2-3-9"/><path d="M13.7 21a2 2 0 0 1-3.4 0"/></svg>
              @if (unread() > 0) { <span class="count">{{ unread() > 99 ? '99+' : unread() }}</span> }
            </a>
          }
          <button class="iconbtn" (click)="theme.cycle()" [attr.aria-label]="themeLabel() | t" [title]="themeLabel() | t">
            @switch (theme.mode()) {
              @case ('light') {
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/></svg>
              }
              @default {
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8Z"/></svg>
              }
            }
          </button>

          @if (auth.loggedIn()) {
            <div class="account">
              <button class="me" (click)="accountOpen.set(!accountOpen()); $event.stopPropagation()" [attr.aria-expanded]="accountOpen()"
                      [attr.aria-label]="'nav.account' | t">{{ initial() }}</button>
              @if (accountOpen()) {
                <div class="menu" role="menu" (click)="$event.stopPropagation()">
                  <div class="who">
                    <strong>{{ auth.user()?.username }}</strong>
                    <span class="muted small">{{ rolesLabel() }}</span>
                  </div>
                  @if (auth.role() !== 'ADMIN' && !both()) {
                    <a role="menuitem" [routerLink]="['/add-role']" [queryParams]="{ to: missingRole() }" (click)="accountOpen.set(false)">
                      ＋ {{ addRoleLabel() | t }}</a>
                  }
                  @if (auth.role() !== 'ADMIN') {
                    <a role="menuitem" routerLink="/account" (click)="accountOpen.set(false)">{{ 'setup.menu' | t }}</a>
                  }
                  @if (auth.role() === 'ADMIN') {
                    <!-- only admins have passwords; everyone else signs in with Google -->
                    <a role="menuitem" routerLink="/account/password" (click)="accountOpen.set(false)">
                      {{ (auth.user()?.hasPassword === false ? 'pw.setTitle' : 'pw.changeTitle') | t }}</a>
                  }
                  <button role="menuitem" class="danger-item" (click)="accountOpen.set(false); auth.logout()">{{ 'nav.logout' | t }}</button>
                </div>
              }
            </div>
          } @else {
            <div class="guest">
              <a class="btn ghost login" routerLink="/login">{{ 'nav.login' | t }}</a>
              <a class="btn" routerLink="/register">{{ 'nav.register' | t }}</a>
            </div>
          }
        </div>
      </div>
      @if (menuOpen() && auth.loggedIn()) {
        <div class="drawer">
          <nav [attr.aria-label]="'nav.menu' | t"><ng-container *ngTemplateOutlet="links" /></nav>
        </div>
      }
    </header>
    @if (auth.loggedIn()) { <app-account-banner /> }

    <ng-template #links>
      @if (auth.role() === 'ADMIN') {
        <a routerLink="/admin/stats" routerLinkActive="active">{{ 'nav.adminStats' | t }}</a>
        <a routerLink="/admin/verifications" routerLinkActive="active">{{ 'nav.adminVerifications' | t }}</a>
        <a routerLink="/admin/reports" routerLinkActive="active">{{ 'nav.adminReports' | t }}</a>
        <a routerLink="/admin/payments" routerLinkActive="active">{{ 'nav.adminPayments' | t }}</a>
        <a routerLink="/admin/users" routerLinkActive="active">{{ 'nav.adminUsers' | t }}</a>
        <a routerLink="/admin/companies" routerLinkActive="active">{{ 'nav.adminCompanies' | t }}</a>
        <a routerLink="/admin/categories" routerLinkActive="active">{{ 'nav.adminCategories' | t }}</a>
        <a routerLink="/admin/skills" routerLinkActive="active">{{ 'nav.adminSkills' | t }}</a>
        <a routerLink="/admin/admins" routerLinkActive="active">{{ 'nav.adminAdmins' | t }}</a>
        <a routerLink="/admin/settings" routerLinkActive="active">{{ 'nav.adminSettings' | t }}</a>
      } @else {
        <!-- every role the account holds, side by side: nothing to switch -->
        <a routerLink="/opportunities" routerLinkActive="active">{{ 'nav.opportunities' | t }}</a>
        @if (auth.holds('CANDIDATE')) {
          <!-- chats live in each request: unread messages as a job seeker show here -->
          <a routerLink="/candidate/requests" routerLinkActive="active">{{ 'nav.myRequests' | t }}
            @if (candidateChats() > 0) { <span class="pill" [title]="'inbox.unread' | t: { n: candidateChats() }">{{ candidateChats() > 99 ? '99+' : candidateChats() }}</span> }</a>
        }
        @if (auth.holds('REFERRER')) {
          <!-- …and unread messages as a referrer here -->
          <a routerLink="/referrer/requests" routerLinkActive="active">{{ 'nav.incoming' | t }}
            @if (referrerChats() > 0) { <span class="pill" [title]="'inbox.unread' | t: { n: referrerChats() }">{{ referrerChats() > 99 ? '99+' : referrerChats() }}</span> }</a>
          <a routerLink="/referrer/offers" routerLinkActive="active">{{ 'nav.myOffers' | t }}</a>
          <a routerLink="/referrer/post" routerLinkActive="active">{{ 'nav.post' | t }}</a>
          <a routerLink="/referrer/commissions" routerLinkActive="active">{{ 'nav.commissions' | t }}</a>
        }
        @if (auth.holds('CANDIDATE')) {
          <a routerLink="/candidate/profile" routerLinkActive="active">{{ (both() ? 'nav.cvProfile' : 'nav.profile') | t }}</a>
        }
        @if (auth.holds('REFERRER')) {
          <a routerLink="/referrer/profile" routerLinkActive="active">{{ (both() ? 'nav.referrerProfile' : 'nav.profile') | t }}</a>
        }
      }
    </ng-template>

    <div id="content"><router-outlet /></div>
    <app-toasts />
  `,
})
export class AppComponent {
  auth = inject(AuthService);
  i18n = inject(I18n);
  theme = inject(ThemeService);
  private api = inject(Api);
  private router = inject(Router);
  private realtime = inject(Realtime);
  private destroyRef = inject(DestroyRef);
  unread = signal(0);
  /** Unread chat messages, per side: each side keeps its own chats. */
  candidateChats = signal(0);
  referrerChats = signal(0);
  menuOpen = signal(false);
  accountOpen = signal(false);

  /** Holds both roles: everything for both shows at once. */
  both = computed(() => this.auth.holds('CANDIDATE') && this.auth.holds('REFERRER'));
  /** The role a single-role user can add. */
  missingRole = computed(() => (this.auth.holds('CANDIDATE') ? 'REFERRER' : 'CANDIDATE'));
  addRoleLabel = computed(() => (this.missingRole() === 'REFERRER' ? 'mode.becomeReferrer' : 'mode.becomeCandidate'));
  initial = computed(() => (this.auth.user()?.username ?? '?').charAt(0).toUpperCase());
  rolesLabel = computed(() => {
    const me = this.auth.user();
    if (!me) return '';
    return (me.roles ?? [me.role]).map(r => this.i18n.t('mode.' + r)).join(' · ');
  });
  themeLabel = computed(() => 'theme.' + this.theme.mode());

  constructor() {
    // Unread badges: re-counted on navigation, on anything live (chat notifications are grouped, so we
    // can't just add one) and every 30 seconds.
    const refresh$ = merge(interval(30_000), this.router.events.pipe(filter(e => e instanceof NavigationEnd)),
      this.realtime.notifications$, this.realtime.chat$, this.realtime.readLocally$, this.realtime.notificationsRead$, this.realtime.reconnected$).pipe(
      startWith(0),
      debounceTime(300),
      filter(() => this.auth.loggedIn()),
      takeUntilDestroyed(this.destroyRef),
    );
    refresh$.pipe(switchMap(() => this.api.unreadCount())).subscribe({ next: r => this.unread.set(r.count), error: () => {} });
    // admins have no chats of their own
    refresh$.pipe(filter(() => this.auth.holds('CANDIDATE')), switchMap(() => this.api.chatUnread('CANDIDATE')))
      .subscribe({ next: r => this.candidateChats.set(r.count), error: () => {} });
    refresh$.pipe(filter(() => this.auth.holds('REFERRER')), switchMap(() => this.api.chatUnread('REFERRER')))
      .subscribe({ next: r => this.referrerChats.set(r.count), error: () => {} });
    effect(() => { if (!this.auth.loggedIn()) { this.unread.set(0); this.candidateChats.set(0); this.referrerChats.set(0); } });
    // menus close when you go somewhere
    this.router.events.pipe(filter(e => e instanceof NavigationEnd), takeUntilDestroyed(this.destroyRef))
      .subscribe(() => { this.menuOpen.set(false); this.accountOpen.set(false); });
  }

  @HostListener('document:click') closeAccount() { this.accountOpen.set(false); }
  @HostListener('document:keydown.escape') closeAll() { this.accountOpen.set(false); this.menuOpen.set(false); }
}
