import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { AdminFeedback, FeedbackStatus } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast } from '../../shared/shared';
import { AdminCounts } from './admin-shell.component';

/**
 * Problems and suggestions people send from the app's settings (newest first). Reply (they get it as an alert)
 * or mark it done without a reply.
 */
@Component({
  selector: 'app-admin-feedback',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe],
  template: `
    <main class="container stack">
      <h1>{{ 'adm.feedback.title' | t }}</h1>
      <p class="muted small">{{ 'adm.feedback.text' | t }}</p>
      <div class="row">
        @for (s of statuses; track s) {
          <button [class.secondary]="status() !== s" (click)="status.set(s); load()">{{ 'adm.feedback.status.' + s | t }}</button>
        }
      </div>
      @if (items().length === 0) { <div class="empty"><span class="icon" aria-hidden="true">📭</span><span>{{ 'common.empty' | t }}</span></div> }
      @for (f of items(); track f.feedback.id) {
        <div class="card stack" style="gap:.5rem">
          <div class="row spread">
            <strong>{{ 'adm.feedback.kind.' + f.feedback.kind | t }}</strong>
            <span class="small muted">{{ i18n.date(f.feedback.createdAt) }}@if (f.feedback.platform) { · {{ f.feedback.platform }} }</span>
          </div>
          <span class="small muted">
            <a [routerLink]="['/admin/users', f.userId]">&#64;{{ f.username || f.userId }}</a>@if (f.email) { · {{ f.email }} }
          </span>
          <p class="user-text" style="margin:0;white-space:pre-wrap">{{ f.feedback.message }}</p>
          @if (f.feedback.screenshotFileId) {
            <button class="link small" style="align-self:flex-start" (click)="open(f.feedback.screenshotFileId)">📎 {{ 'adm.feedback.screenshot' | t }} ↗</button>
          }
          @if (f.feedback.status === 'OPEN') {
            <textarea rows="3" maxlength="2000" [(ngModel)]="replies[f.feedback.id]" [placeholder]="'adm.feedback.replyPlaceholder' | t"></textarea>
            <div class="row">
              <button [disabled]="busy() === f.feedback.id" (click)="reply(f.feedback.id)">{{ 'adm.feedback.reply' | t }}</button>
              <button class="secondary" [disabled]="busy() === f.feedback.id" (click)="done(f.feedback.id)">{{ 'adm.feedback.done' | t }}</button>
            </div>
          } @else if (f.feedback.reply) {
            <div class="notice small" style="margin:0"><strong>{{ 'adm.feedback.yourReply' | t }}</strong>&nbsp;<span class="user-text">{{ f.feedback.reply }}</span></div>
          }
        </div>
      }
    </main>`,
})
export class AdminFeedbackComponent implements OnInit {
  private api = inject(Api);
  private toast = inject(Toast);
  private counts = inject(AdminCounts);
  i18n = inject(I18n);
  statuses: FeedbackStatus[] = ['OPEN', 'DONE'];
  status = signal<FeedbackStatus>('OPEN');
  items = signal<AdminFeedback[]>([]);
  busy = signal<number | null>(null);
  replies: Record<number, string> = {};

  ngOnInit() { this.load(); }
  load() { this.api.adminFeedback(this.status()).subscribe(l => this.items.set(l)); }

  reply(id: number) {
    const text = (this.replies[id] ?? '').trim();
    if (!text) { this.toast.err(this.i18n.t('err.REPLY_REQUIRED')); return; }
    this.busy.set(id);
    this.api.replyFeedback(id, text).subscribe({
      next: () => { this.busy.set(null); this.toast.ok(this.i18n.t('adm.feedback.replied')); this.load(); this.counts.refresh(); },
      error: e => { this.busy.set(null); this.toast.err(this.i18n.error(e)); },
    });
  }

  done(id: number) {
    this.busy.set(id);
    this.api.feedbackDone(id).subscribe({
      next: () => { this.busy.set(null); this.load(); this.counts.refresh(); },
      error: e => { this.busy.set(null); this.toast.err(this.i18n.error(e)); },
    });
  }

  open(fileId: number) {
    this.api.downloadUrl(fileId).subscribe({ next: d => window.open(d.url, '_blank', 'noopener'), error: e => this.toast.err(this.i18n.error(e)) });
  }
}
