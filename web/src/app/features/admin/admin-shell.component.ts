import { Component, DestroyRef, Injectable, OnInit, computed, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { NavigationEnd, Router, RouterLink, RouterLinkActive, RouterOutlet } from '@angular/router';
import { debounceTime, filter, interval, merge, startWith } from 'rxjs';
import { AdminIcon, AdminIconComponent } from './admin-icon.component';
import { Api } from '../../core/api.service';
import { AdminStats } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Realtime } from '../../core/realtime.service';
import { SkeletonComponent } from '../../shared/shared';

/** The admin numbers, shared by the sidebar badges and the dashboard; fresh on every page change and each minute. */
@Injectable({ providedIn: 'root' })
export class AdminCounts {
  private api = inject(Api);
  readonly stats = signal<AdminStats | null>(null);
  refresh() { this.api.adminStats().subscribe({ next: s => this.stats.set(s), error: () => {} }); }
}

/** One thing waiting for an admin: how many, what it is, and the page that handles it. */
interface Todo { key: string; n: number; icon: AdminIcon; link: string; query?: Record<string, string>; }

function todos(s: AdminStats): Todo[] {
  return [
    { key: 'accounts', n: s.accountsToReview, icon: 'person', link: '/admin/users', query: { approval: 'PENDING' } },
    { key: 'companies', n: s.pendingVerifications, icon: 'building', link: '/admin/verifications' },
    { key: 'reports', n: s.openReports, icon: 'flag', link: '/admin/reports' },
    { key: 'feedback', n: s.openFeedback, icon: 'message', link: '/admin/feedback' },
    { key: 'payments', n: s.paymentsToConfirm, icon: 'card', link: '/admin/payments', query: { tab: 'toConfirm' } },
    { key: 'payouts', n: s.payoutsToSend, icon: 'send', link: '/admin/payments', query: { tab: 'payouts' } },
    { key: 'proofs', n: s.proofsToCheck, icon: 'receipt', link: '/admin/payments', query: { tab: 'commissions' } },
  ];
}

/**
 * The admin area: a sidebar in three plain groups (what needs you, what you manage, settings) with a count on
 * every queue, and the page on the right. On small screens the sidebar becomes a row of chips above the page.
 */
@Component({
  selector: 'app-admin-shell',
  standalone: true,
  imports: [AdminIconComponent, RouterOutlet, RouterLink, RouterLinkActive, TranslatePipe],
  styles: [`
    .shell { max-width: 1320px; margin-inline: auto; padding: 1.25rem 1rem 3rem; display: grid; grid-template-columns: 236px minmax(0, 1fr); gap: 1.5rem; align-items: start; }
    aside { position: sticky; top: 90px; max-height: calc(100dvh - 110px); overflow-y: auto; scrollbar-width: thin; display: flex; flex-direction: column; gap: 1.1rem; padding: 1rem .7rem; }
    .group { display: flex; flex-direction: column; gap: .1rem; }
    .group h2 { font-size: .7rem; letter-spacing: .08em; text-transform: uppercase; color: var(--muted); margin: 0 .6rem .35rem; font-weight: 700; }
    aside a { display: flex; align-items: center; gap: .6rem; padding: .5rem .6rem; border-radius: 9px; color: var(--text); font-weight: 550; font-size: .92rem; }
    aside a:hover { background: var(--surface-2); text-decoration: none; }
    aside a.active { background: var(--brand-soft); color: var(--brand-soft-ink); font-weight: 700; box-shadow: inset 3px 0 var(--brand); }
    aside a .n { margin-inline-start: auto; min-width: 1.4rem; padding: 0 .45rem; border-radius: 999px; font-size: .74rem; font-weight: 700;
      text-align: center; background: var(--warn-soft); color: var(--warn); line-height: 1.35rem; }
    .main { min-width: 0; }
    @media (max-width: 900px) {
      .shell { grid-template-columns: minmax(0, 1fr); gap: .75rem; padding-top: .75rem; }
      aside { position: static; max-height: none; flex-direction: row; overflow-x: auto; padding: .4rem; gap: .25rem; scrollbar-width: thin; }
      .group { flex-direction: row; gap: .25rem; }
      .group h2 { display: none; }
      aside a { white-space: nowrap; min-height: 44px; }
      aside a.active { box-shadow: inset 0 -3px var(--brand); }
    }
  `],
  template: `
    <div class="shell">
      <aside class="card" [attr.aria-label]="'adm.nav' | t">
        <div class="group">
          <a routerLink="/admin" [routerLinkActiveOptions]="{ exact: true }" routerLinkActive="active"><app-admin-icon name="home" />{{ 'adm.home' | t }}
            @if (total() > 0) { <span class="n">{{ total() }}</span> }</a>
        </div>
        <div class="group">
          <h2>{{ 'adm.group.todo' | t }}</h2>
          <a routerLink="/admin/verifications" routerLinkActive="active"><app-admin-icon name="building" />{{ 'adm.nav.companies' | t }}
            @if (s()?.pendingVerifications) { <span class="n">{{ s()!.pendingVerifications }}</span> }</a>
          <a routerLink="/admin/reports" routerLinkActive="active"><app-admin-icon name="flag" />{{ 'adm.nav.reports' | t }}
            @if (s()?.openReports) { <span class="n">{{ s()!.openReports }}</span> }</a>
          <a routerLink="/admin/feedback" routerLinkActive="active"><app-admin-icon name="message" />{{ 'adm.nav.feedback' | t }}
            @if (s()?.openFeedback) { <span class="n">{{ s()!.openFeedback }}</span> }</a>
          <a routerLink="/admin/payments" routerLinkActive="active"><app-admin-icon name="card" />{{ 'adm.nav.payments' | t }}
            @if (money() > 0) { <span class="n">{{ money() }}</span> }</a>
        </div>
        <div class="group">
          <h2>{{ 'adm.group.manage' | t }}</h2>
          <a routerLink="/admin/users" routerLinkActive="active"><app-admin-icon name="people" />{{ 'adm.nav.people' | t }}
            @if (s()?.accountsToReview) { <span class="n">{{ s()!.accountsToReview }}</span> }</a>
          <a routerLink="/admin/companies" routerLinkActive="active"><app-admin-icon name="briefcase" />{{ 'adm.nav.companyList' | t }}</a>
          <a routerLink="/admin/categories" routerLinkActive="active"><app-admin-icon name="folder" />{{ 'adm.nav.categories' | t }}</a>
          <a routerLink="/admin/skills" routerLinkActive="active"><app-admin-icon name="skills" />{{ 'adm.nav.skills' | t }}</a>
          <a routerLink="/admin/blacklist" routerLinkActive="active"><app-admin-icon name="blocked" />{{ 'adm.nav.blacklist' | t }}</a>
          <a routerLink="/admin/stats" routerLinkActive="active"><app-admin-icon name="stats" />{{ 'adm.nav.numbers' | t }}</a>
        </div>
        <div class="group">
          <h2>{{ 'adm.group.settings' | t }}</h2>
          <a routerLink="/admin/admins" routerLinkActive="active"><app-admin-icon name="shield" />{{ 'adm.nav.admins' | t }}</a>
          <a routerLink="/admin/settings" routerLinkActive="active"><app-admin-icon name="settings" />{{ 'adm.nav.settings' | t }}</a>
        </div>
      </aside>
      <div class="main admin-main"><router-outlet /></div>
    </div>`,
})
export class AdminShellComponent implements OnInit {
  private counts = inject(AdminCounts);
  private router = inject(Router);
  private realtime = inject(Realtime);
  private destroyRef = inject(DestroyRef);
  s = this.counts.stats;
  money = computed(() => { const x = this.s(); return x ? x.paymentsToConfirm + x.payoutsToSend + x.proofsToCheck : 0; });
  total = computed(() => { const x = this.s(); return x ? todos(x).reduce((n, t) => n + t.n, 0) : 0; });

  ngOnInit() {
    merge(this.router.events.pipe(filter(e => e instanceof NavigationEnd)), this.realtime.notifications$, interval(60_000))
      .pipe(startWith(0), debounceTime(250), takeUntilDestroyed(this.destroyRef))
      .subscribe(() => this.counts.refresh());
  }
}

/**
 * Admin home: what needs doing today, biggest first, each a card that opens the right list. When nothing is
 * waiting it says so. Below, a few numbers at a glance; the full numbers have their own page.
 */
@Component({
  selector: 'app-admin-home',
  standalone: true,
  imports: [AdminIconComponent, RouterLink, TranslatePipe, SkeletonComponent],
  styles: [`
    .hello { padding: 1.6rem; background: var(--brand-soft); border-radius: var(--radius); }
    .hello h1 { margin: 0; color: var(--brand-soft-ink); }
    .todos { display: grid; gap: .8rem; grid-template-columns: repeat(auto-fill, minmax(min(100%, 250px), 1fr)); }
    .todo { display: flex; gap: .9rem; align-items: center; color: inherit; padding: 1.1rem; }
    .todo:hover { text-decoration: none; border-color: var(--brand); box-shadow: var(--shadow-lg, 0 6px 20px rgb(0 0 0 / .08)); }
    .todo .ic { font-size: 1.5rem; width: 2.8rem; height: 2.8rem; border-radius: 12px; background: var(--brand-soft); color: var(--brand-soft-ink); display: grid; place-items: center; flex: none; }
    .todo .n { font-size: 1.7rem; font-weight: 800; line-height: 1; }
    .todo .what { font-weight: 650; }
    .todo .why { color: var(--muted); font-size: .82rem; }
    .todo .go { margin-inline-start: auto; color: var(--brand); font-weight: 700; }
    .done { display: flex; gap: 1rem; align-items: center; padding: 1.4rem; background: var(--good-soft); color: var(--good); border-color: transparent; }
    .done .big { font-size: 2rem; }
    .kpis { display: grid; gap: .8rem; grid-template-columns: repeat(auto-fit, minmax(min(100%, 250px), 1fr)); }
    @media (max-width: 620px) { .kpis { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
    .kpi .v { font-size: 1.5rem; font-weight: 700; font-variant-numeric: tabular-nums; margin-top: .4rem; }
    h2 { font-size: 1.05rem; margin: .5rem 0 0; }
  `],
  template: `
    <div class="stack" style="gap:1.25rem">
      <div class="hello">
        <h1>{{ greeting() | t }}</h1>
        <p class="muted" style="margin:.25rem 0 0">{{ (waiting().length ? 'adm.home.sub' : 'adm.home.subDone') | t }}</p>
      </div>

      @if (s(); as x) {
        @if (waiting().length) {
          <div class="todos">
            @for (t of waiting(); track t.key) {
              <a class="card todo" [routerLink]="t.link" [queryParams]="t.query ?? {}">
                <span class="ic" aria-hidden="true"><app-admin-icon [name]="t.icon" /></span>
                <span class="stack" style="gap:.15rem">
                  <span class="n">{{ t.n }}</span>
                  <span class="what">{{ 'adm.todo.' + t.key | t }}</span>
                  <span class="why">{{ 'adm.todo.' + t.key + '.why' | t }}</span>
                </span>
                <span class="go" aria-hidden="true">→</span>
              </a>
            }
          </div>
        } @else {
          <div class="card done"><span class="big" aria-hidden="true">✓</span>
            <div><strong>{{ 'adm.allDone' | t }}</strong><div class="small">{{ 'adm.allDoneText' | t }}</div></div></div>
        }

        <h2>{{ 'adm.glance' | t }}</h2>
        <div class="kpis">
          <div class="card kpi"><div class="muted small">{{ 'adm.kpi.seekers' | t }}</div><div class="v">{{ side('CANDIDATE') }}</div></div>
          <div class="card kpi"><div class="muted small">{{ 'adm.kpi.referrers' | t }}</div><div class="v">{{ side('REFERRER') }}</div></div>
          <div class="card kpi"><div class="muted small">{{ 'adm.kpi.openJobs' | t }}</div><div class="v">{{ openJobs() }}</div></div>
          <div class="card kpi"><div class="muted small">{{ 'adm.kpi.activeRequests' | t }}</div><div class="v">{{ activeRequests() }}</div></div>
          <div class="card kpi"><div class="muted small">{{ 'admin.kpi.revenue' | t }}</div><div class="v">{{ i18n.money(x.revenueCollected) }}</div></div>
          <div class="card kpi"><div class="muted small">{{ 'admin.kpi.outstanding' | t }}</div><div class="v">{{ i18n.money(x.commissionOutstanding) }}</div></div>
        </div>
        <a routerLink="/admin/stats" class="small">{{ 'adm.allNumbers' | t }} →</a>
      } @else {
        <app-skeleton />
      }
    </div>`,
})
export class AdminHomeComponent {
  private counts = inject(AdminCounts);
  i18n = inject(I18n);
  s = this.counts.stats;
  waiting = computed(() => { const x = this.s(); return x ? todos(x).filter(t => t.n > 0).sort((a, b) => b.n - a.n) : []; });
  openJobs = computed(() => this.s()?.opportunities['OPEN'] || 0);

  /** Accounts holding that side (someone with both counts on each). */
  side(role: string) { return Object.values(this.s()?.users[role] ?? {}).reduce((a, b) => a + b, 0); }
  activeRequests = computed(() => {
    const r = this.s()?.requests ?? {};
    return ['REQUESTED', 'UNDER_REVIEW', 'ACCEPTED', 'REFERRED', 'INTERVIEW_SCHEDULED', 'PAID'].reduce((n, k) => n + (r[k] ?? 0), 0);
  });

  greeting() {
    const h = new Date().getHours();
    return h < 12 ? 'adm.morning' : h < 18 ? 'adm.afternoon' : 'adm.evening';
  }

  constructor() { if (!this.s()) this.counts.refresh(); }
}
