import { Component, DestroyRef, OnInit, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { Router } from '@angular/router';
import { Api } from '../../core/api.service';
import { AppNotification, RequestStatus } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Realtime } from '../../core/realtime.service';
import { StatusBadgeComponent } from '../../shared/shared';

/** subject: the job and company a request alert is about; status: the new status of a status change. */
interface Row { n: AppNotification; text: string; link?: string; subject?: string; status?: RequestStatus; }

const STATUSES = new Set<string>(['REQUESTED', 'UNDER_REVIEW', 'ACCEPTED', 'REFERRED', 'INTERVIEW_SCHEDULED', 'PAID', 'COMPLETED',
  'REJECTED', 'EXPIRED', 'CLOSED_BY_REFERRER', 'OPPORTUNITY_DELETED', 'NOT_SELECTED', 'CANCELLED']);

@Component({
  selector: 'app-notifications',
  standalone: true,
  imports: [TranslatePipe, StatusBadgeComponent],
  styles: [`
    .narrow { max-width: 720px; }
    .item { text-align: start; color: inherit; display: block; width: 100%; white-space: normal; height: auto; font-weight: 450; }
    .item:hover { border-color: var(--brand); box-shadow: var(--shadow); }
    .item.fresh { border-inline-start: 4px solid var(--brand); font-weight: 600; }
    .subject { font-weight: 700; margin-bottom: .3rem; }
    .meta { margin-top: .6rem; gap: .5rem; }
  `],
  template: `
    <main class="container narrow stack">
      <div class="row spread">
        <h1>{{ 'notif.title' | t }}</h1>
        <button class="secondary" (click)="readAll()">{{ 'notif.markAll' | t }}</button>
      </div>
      @if (rows().length === 0) { <div class="empty"><span class="icon" aria-hidden="true">📭</span><span>{{ 'common.empty' | t }}</span></div> }
      @for (r of rows(); track r.n.id) {
        <button class="card item" [class.fresh]="!r.n.readAt"
                [style.background]="r.n.readAt ? 'var(--surface)' : 'var(--brand-soft)'" (click)="open(r)">
          @if (r.subject) { <div class="subject">{{ r.subject }}</div> }
          <div>{{ r.text }}</div>
          <div class="row meta">
            @if (r.status) { <app-status [status]="r.status" /> }
            <span class="muted small">{{ i18n.date(r.n.createdAt) }}</span>
          </div>
        </button>
      }
    </main>`,
})
export class NotificationsComponent implements OnInit {
  private api = inject(Api);
  private router = inject(Router);
  private realtime = inject(Realtime);
  private destroyRef = inject(DestroyRef);
  i18n = inject(I18n);
  rows = signal<Row[]>([]);

  ngOnInit() {
    this.load();
    // a new notification while this page is open shows up here too
    this.realtime.notifications$.pipe(takeUntilDestroyed(this.destroyRef)).subscribe(() => this.load());
  }

  load() {
    this.api.notifications().subscribe(list => this.rows.set(list.map(n => this.render(n))));
  }

  private render(n: AppNotification): Row {
    let p: Record<string, unknown> = {};
    try { p = JSON.parse(n.payloadJson); } catch { /* keep empty */ }
    if (typeof p['to'] === 'string') p['toLabel'] = this.i18n.t('status.' + p['to']);
    // some notifications come in variants (e.g. what to do next after approval)
    const base = 'notif.' + n.type;
    // a variant (e.g. what to do next after approval), or for a status change what it means: by the new status,
    // and where it came from when that matters (expired before or after the referrer accepted)
    const to = n.type === 'REQUEST_STATUS_CHANGED' && typeof p['to'] === 'string' ? p['to'] : '';
    const keys = [
      ...(typeof p['variant'] === 'string' ? [base + '.' + p['variant']] : []),
      ...(to ? [base + '.' + to + '.' + p['from'], base + '.' + to] : []),
      base,
    ];
    const key = keys.find(k => this.i18n.has(k)) ?? 'notif.default';
    const title = p['opportunityTitle'], company = p['company'];
    const subject = title ? (company ? `${title} · ${company}` : String(title))
      : p['requestId'] != null ? this.i18n.t('notif.requestNo', { id: p['requestId'] }) : undefined;
    return { n, text: this.i18n.t(key, p), link: p['link'] as string | undefined, subject,
      status: STATUSES.has(to) ? (to as RequestStatus) : undefined };
  }

  open(r: Row) {
    if (!r.n.readAt) this.api.markRead(r.n.id).subscribe(() => this.realtime.notificationsRead$.next());
    if (r.link) this.router.navigateByUrl(r.link.replace(/\/(payment|chat)$/, ''));
    else this.load();
  }

  /** Everything read: the list and the bell's count update right away, no reload. */
  readAll() {
    this.api.markAllRead().subscribe(() => {
      this.rows.update(rows => rows.map(r => (r.n.readAt ? r : { ...r, n: { ...r.n, readAt: new Date().toISOString() } })));
      this.realtime.notificationsRead$.next();
      this.load();
    });
  }
}
