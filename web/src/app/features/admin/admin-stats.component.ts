import { Component, OnInit, computed, inject, signal } from '@angular/core';
import { RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { AdminStats } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';

/** Admin home: the basic numbers from spec 11, plus shortcuts to the queues that need action. */
import { SkeletonComponent } from '../../shared/shared';

@Component({
  selector: 'app-admin-stats',
  standalone: true,
  imports: [RouterLink, TranslatePipe, SkeletonComponent],
  styles: [`
    .kpis { display: grid; gap: 1rem; grid-template-columns: repeat(auto-fill, minmax(165px, 1fr)); }
    .kpi .v { font-size: 1.6rem; font-weight: 700; }
    .kpi { display: flex; flex-direction: column; justify-content: space-between; gap: .5rem; font-variant-numeric: tabular-nums; }
    a.kpi .v { color: var(--brand); }
    .track { height: 8px; background: var(--surface-3); border-radius: 4px; }
    .bar { height: 8px; border-radius: 4px; background: var(--brand); }
    td.num { text-align: end; font-variant-numeric: tabular-nums; }
  `],
  template: `
    <main class="container stack">
      <h1>{{ 'admin.statsTitle' | t }}</h1>
      @if (s(); as x) {
        <div class="kpis">
          <a class="card kpi" routerLink="/admin/verifications" style="color:inherit;text-decoration:none">
            <div class="muted small">{{ 'admin.kpi.pendingVerifications' | t }}</div><div class="v">{{ x.pendingVerifications }}</div></a>
          <a class="card kpi" routerLink="/admin/reports" style="color:inherit;text-decoration:none">
            <div class="muted small">{{ 'admin.kpi.openReports' | t }}</div><div class="v">{{ x.openReports }}</div></a>
          <div class="card kpi"><div class="muted small">{{ 'admin.kpi.gmv' | t }}</div><div class="v">{{ i18n.money(x.gmv) }}</div></div>
          <div class="card kpi"><div class="muted small">{{ 'admin.kpi.revenue' | t }}</div><div class="v">{{ i18n.money(x.revenueCollected) }}</div></div>
          <a class="card kpi" routerLink="/admin/payments" style="color:inherit;text-decoration:none">
            <div class="muted small">{{ 'admin.kpi.outstanding' | t }}</div><div class="v">{{ i18n.money(x.commissionOutstanding) }}</div></a>
        </div>

        <div class="grid">
          <section class="card stack">
            <h3>{{ 'admin.usersTitle' | t }}</h3>
            <table><tbody>
              @for (r of userRows(); track r.label) { <tr><td>{{ r.label }}</td><td class="num">{{ r.n }}</td></tr> }
            </tbody></table>
          </section>
          <section class="card stack">
            <h3>{{ 'nav.opportunities' | t }}</h3>
            <table><tbody>
              @for (r of rows(x.opportunities, 'opp.status.'); track r.label) { <tr><td>{{ r.label }}</td><td class="num">{{ r.n }}</td></tr> }
            </tbody></table>
          </section>
          <section class="card stack">
            <h3>{{ 'req.title' | t }}</h3>
            <table><tbody>
              @for (r of rows(x.requests, 'status.'); track r.label) {
                <tr><td>{{ r.label }}</td><td style="width:40%"><div class="track"><div class="bar" [style.width.%]="r.pct"></div></div></td><td class="num">{{ r.n }}</td></tr>
              }
            </tbody></table>
          </section>
        </div>
      } @else {
        <app-skeleton />
      }
    </main>`,
})
export class AdminStatsComponent implements OnInit {
  private api = inject(Api);
  i18n = inject(I18n);
  s = signal<AdminStats | null>(null);

  userRows = computed(() => {
    const x = this.s();
    if (!x) return [];
    const out: { label: string; n: number }[] = [];
    for (const [role, byStatus] of Object.entries(x.users)) {
      for (const [status, n] of Object.entries(byStatus)) {
        out.push({ label: `${this.i18n.t('actor.' + role)} · ${this.i18n.t('admin.userStatus.' + status)}`, n });
      }
    }
    return out;
  });

  ngOnInit() { this.api.adminStats().subscribe(x => this.s.set(x)); }

  rows(m: Record<string, number>, prefix: string) {
    const total = Object.values(m).reduce((a, b) => a + b, 0) || 1;
    return Object.entries(m).sort((a, b) => b[1] - a[1])
      .map(([k, n]) => ({ label: this.i18n.has(prefix + k) ? this.i18n.t(prefix + k) : k, n, pct: Math.round((n / total) * 100) }));
  }
}
