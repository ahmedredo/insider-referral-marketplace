import { Component, OnInit, inject, signal } from '@angular/core';
import { Router } from '@angular/router';
import { Api } from '../../core/api.service';
import { AppNotification } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';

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
        <button class="card" style="text-align:start;color:inherit;display:block;width:100%"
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
  i18n = inject(I18n);
  rows = signal<Row[]>([]);

  ngOnInit() { this.load(); }

  load() {
    this.api.notifications().subscribe(list => this.rows.set(list.map(n => this.render(n))));
  }

  private render(n: AppNotification): Row {
    let p: Record<string, unknown> = {};
    try { p = JSON.parse(n.payloadJson); } catch { /* keep empty */ }
    if (typeof p['to'] === 'string') p['toLabel'] = this.i18n.t('status.' + p['to']);
    const key = 'notif.' + n.type;
    return { n, text: this.i18n.t(this.i18n.has(key) ? key : 'notif.default', p), link: p['link'] as string | undefined };
  }

  open(r: Row) {
    if (!r.n.readAt) this.api.markRead(r.n.id).subscribe();
    if (r.link) this.router.navigateByUrl(r.link.replace(/\/(payment|chat)$/, ''));
    else this.load();
  }

  readAll() { this.api.markAllRead().subscribe(() => this.load()); }
}
