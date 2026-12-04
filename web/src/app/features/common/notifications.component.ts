import { Component, DestroyRef, OnInit, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { Router } from '@angular/router';
import { Api } from '../../core/api.service';
import { AppNotification } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Realtime } from '../../core/realtime.service';

interface Row { n: AppNotification; text: string; link?: string; }

@Component({
  selector: 'app-notifications',
  standalone: true,
  imports: [TranslatePipe],
  template: `
    <main class="container narrow stack">
      <div class="row spread">
        <h1>{{ 'notif.title' | t }}</h1>
        <button class="secondary" (click)="readAll()">{{ 'notif.markAll' | t }}</button>
      </div>
      @if (rows().length === 0) { <div class="empty"><span class="icon" aria-hidden="true">📭</span><span>{{ 'common.empty' | t }}</span></div> }
      @for (r of rows(); track r.n.id) {
        <button class="card" style="text-align:start;color:inherit;display:block;width:100%;white-space:normal;height:auto"
                [style.background]="r.n.readAt ? 'var(--surface)' : 'var(--brand-soft)'" (click)="open(r)">
          <div>{{ r.text }}</div>
          <div class="muted small">{{ i18n.date(r.n.createdAt) }}</div>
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
    const variant = typeof p['variant'] === 'string' ? base + '.' + p['variant'] : '';
    const key = variant && this.i18n.has(variant) ? variant : base;
    return { n, text: this.i18n.t(this.i18n.has(key) ? key : 'notif.default', p), link: p['link'] as string | undefined };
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
