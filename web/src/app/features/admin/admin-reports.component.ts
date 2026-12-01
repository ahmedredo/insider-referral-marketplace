import { Component, OnInit, inject, signal } from '@angular/core';
import { RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { Report, ReportStatus } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';

@Component({
  selector: 'app-admin-reports',
  standalone: true,
  imports: [RouterLink, TranslatePipe],
  template: `
    <main class="container stack">
      <h1>{{ 'admin.reportsTitle' | t }}</h1>
      <div class="row">
        @for (s of statuses; track s) {
          <button [class.secondary]="status() !== s" (click)="status.set(s); load()">{{ 'report.status.' + s | t }}</button>
        }
      </div>
      @if (items().length === 0) { <div class="empty"><span class="icon" aria-hidden="true">📭</span><span>{{ 'common.empty' | t }}</span></div> }
      @for (r of items(); track r.id) {
        <a class="card row spread" [routerLink]="['/admin/reports', r.id]" style="color:inherit;text-decoration:none">
          <div class="stack" style="gap:.2rem">
            <strong>{{ 'report.reason.' + r.reason | t }}</strong>
            <span class="small muted">{{ 'report.byRole' | t: { role: ('actor.' + r.reporterRole | t) } }} · #{{ r.requestId }} · {{ i18n.date(r.createdAt) }}</span>
            @if (r.description) { <span class="small user-text">{{ r.description }}</span> }
          </div>
          <span class="badge" [attr.data-tone]="r.status === 'OPEN' ? 'bad' : 'muted'">{{ 'report.status.' + r.status | t }}</span>
        </a>
      }
    </main>`,
})
export class AdminReportsComponent implements OnInit {
  private api = inject(Api);
  i18n = inject(I18n);
  statuses: ReportStatus[] = ['OPEN', 'ACTION_TAKEN', 'DISMISSED'];
  status = signal<ReportStatus>('OPEN');
  items = signal<Report[]>([]);

  ngOnInit() { this.load(); }
  load() { this.api.adminReports(this.status()).subscribe(l => this.items.set(l)); }
}
