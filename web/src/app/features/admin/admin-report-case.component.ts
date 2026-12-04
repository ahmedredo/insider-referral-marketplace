import { Component, DestroyRef, OnInit, computed, inject, input, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { ChatMessage, ReportAction, ReportCase } from '../../core/api.models';
import { Realtime } from '../../core/realtime.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { StatusBadgeComponent, Toast, SkeletonComponent } from '../../shared/shared';

/** One dispute, everything needed to decide (spec 7, 11): request, timeline, chat, proofs → action. */
@Component({
  selector: 'app-admin-report-case',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe, StatusBadgeComponent, SkeletonComponent],
  styles: [`
    .layout { display: grid; gap: 1rem; grid-template-columns: minmax(0, 1fr) minmax(0, 1fr); align-items: start; }
    @media (max-width: 820px) { .layout { grid-template-columns: 1fr; } }
    .msg { padding: .4rem .6rem; border-radius: 10px; background: var(--surface-2); }
    .msg.ref { background: var(--brand-soft); }
  `],
  template: `
    <main class="container stack">
      <a routerLink="/admin/reports" class="small">← {{ 'common.back' | t }}</a>
      @if (c(); as k) {
        <div class="row spread">
          <div>
            <h1>{{ 'report.reason.' + k.report.reason | t }}</h1>
            <span class="muted small">{{ 'report.byRole' | t: { role: ('actor.' + k.report.reporterRole | t) } }} · {{ i18n.date(k.report.createdAt) }}</span>
          </div>
          <span class="badge" [attr.data-tone]="k.report.status === 'OPEN' ? 'bad' : 'muted'">{{ 'report.status.' + k.report.status | t }}</span>
        </div>
        @if (k.report.description) { <div class="notice user-text">{{ k.report.description }}</div> }
        @if (k.report.attachmentFileIds.length) {
          <div class="row small">
            @for (f of k.report.attachmentFileIds; track f) { <button class="link" (click)="open(f)">📎 {{ 'chat.attachment' | t }} ↗</button> }
          </div>
        }

        <div class="layout">
          <div class="stack">
            <section class="card stack">
              <div class="row spread">
                <a [routerLink]="['/requests', k.request.id]"><strong>{{ k.request.opportunity.title }}</strong></a>
                <app-status [status]="k.request.status" />
              </div>
              <span class="small muted">{{ k.request.opportunity.companyName }} · {{ i18n.money(k.request.price) }}
                @if (k.request.payoutMode) { · {{ 'payout.' + k.request.payoutMode | t }} }</span>
              <div class="row small">
                <a [routerLink]="['/admin/users', k.reporterId]">{{ 'admin.reporter' | t }} ↗</a>
                <a [routerLink]="['/admin/users', k.reportedId]">{{ 'admin.reported' | t }} ↗</a>
              </div>
            </section>

            <section class="card stack">
              <h3>{{ 'req.timeline' | t }}</h3>
              <ol class="timeline">
                @for (h of k.history; track $index) {
                  <li><strong>{{ 'status.' + h.toStatus | t }}</strong>
                    <div class="muted small">{{ i18n.date(h.createdAt) }} · {{ 'actor.' + h.actorType | t }}</div>
                    @if (h.reasonCode) { <div class="small">{{ i18n.has('reason.' + h.reasonCode) ? ('reason.' + h.reasonCode | t) : h.reasonCode }}</div> }
                    @if (h.reasonText) { <div class="small user-text">{{ h.reasonText }}</div> }</li>
                }
              </ol>
            </section>

            <section class="card stack">
              <h3>{{ 'proof.title' | t }}</h3>
              @if (k.proofs.length === 0) { <p class="muted small">{{ 'proof.none' | t }}</p> }
              @for (p of k.proofs; track p.id) {
                <div class="row spread small">
                  <span>{{ 'proof.type.' + p.type | t }} · {{ 'actor.' + p.uploadedByRole | t }} · {{ i18n.date(p.createdAt) }}</span>
                  <button class="link" (click)="open(p.fileId)">{{ 'common.view' | t }} ↗</button>
                </div>
              }
            </section>
          </div>

          <div class="stack">
            <section class="card stack">
              <h3>{{ 'chat.title' | t }}</h3>
              <p class="muted small">{{ 'admin.messageHint' | t }}</p>
              @if (k.chat.length === 0) { <p class="muted small">{{ 'chat.empty' | t }}</p> }
              @for (m of k.chat; track m.id) {
                <div class="msg" [class.ref]="m.senderRole === 'REFERRER'" [style.background]="m.senderRole === 'ADMIN' ? 'var(--warn-soft)' : null">
                  <div class="small muted">{{ 'actor.' + m.senderRole | t }} · {{ i18n.date(m.createdAt) }}</div>
                  @if (m.body) { <div class="user-text">{{ m.body }}</div> }
                  @if (m.attachmentFileId) { <button class="link small" (click)="open(m.attachmentFileId)">📎 {{ 'chat.attachment' | t }}</button> }
                </div>
              }
              <div class="row">
                <textarea [(ngModel)]="adminMessage" name="am" maxlength="4000" style="flex:1" [placeholder]="'admin.messagePlaceholder' | t"></textarea>
                <button (click)="sendMessage(k.request.id)" [disabled]="!adminMessage.trim()">{{ 'chat.send' | t }}</button>
              </div>
            </section>

            @if (k.report.status === 'OPEN') {
              <section class="card stack">
                <h3>{{ 'admin.decide' | t }}</h3>
                @for (a of actions(); track a) {
                  <label class="inline"><input type="radio" name="action" [value]="a" [(ngModel)]="action"> {{ 'admin.action.' + a | t }}</label>
                }
                <textarea [(ngModel)]="resolution" name="res" [placeholder]="'admin.resolutionNote' | t"></textarea>
                <div><button [class.danger]="action.startsWith('BLOCK')" (click)="resolve()" [disabled]="!action || busy()">{{ 'admin.apply' | t }}</button></div>
              </section>
            } @else {
              <section class="card"><span class="muted small">{{ k.report.resolution }}</span></section>
            }
          </div>
        </div>
      } @else {
        <app-skeleton />
      }
    </main>`,
})
export class AdminReportCaseComponent implements OnInit {
  id = input.required<string>();
  private api = inject(Api);
  private toast = inject(Toast);
  private router = inject(Router);
  i18n = inject(I18n);
  private realtime = inject(Realtime);
  private destroyRef = inject(DestroyRef);
  c = signal<ReportCase | null>(null);
  busy = signal(false);
  action: ReportAction | '' = '';
  resolution = '';
  adminMessage = '';

  sendMessage(requestId: number) {
    this.api.sendChat(requestId, this.adminMessage.trim()).subscribe({
      next: m => { this.adminMessage = ''; this.upsert(m); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  /** Interview-specific actions only make sense while the request sits at the interview step. */
  actions = computed<ReportAction[]>(() => {
    const k = this.c();
    const base: ReportAction[] = ['DISMISS', 'BLOCK_REPORTED', 'BLOCK_REPORTER'];
    if (!k) return base;
    const s = k.request.status;
    // an interview dispute must be decided one way or the other, so it can't simply be dismissed
    if (s === 'INTERVIEW_SCHEDULED' && k.report.reason === 'INTERVIEW_DISPUTE')
      return ['CONFIRM_INTERVIEW', 'CLOSE_WITHOUT_PAYMENT', 'BLOCK_REPORTED', 'BLOCK_REPORTER'];
    if (s === 'INTERVIEW_SCHEDULED') return [...base, 'CONFIRM_INTERVIEW', 'CLOSE_WITHOUT_PAYMENT'];
    if (s === 'REFERRED') return [...base, 'CLOSE_WITHOUT_PAYMENT'];
    return base;
  });

  ngOnInit() {
    this.load();
    // live: what either party writes (or edits / deletes) shows up without reloading
    this.realtime.adminChat$.pipe(takeUntilDestroyed(this.destroyRef))
      .subscribe(m => { if (m.requestId === this.c()?.request.id) this.upsert(m); });
    // after a dropped connection, fetch what was missed meanwhile
    this.realtime.reconnected$.pipe(takeUntilDestroyed(this.destroyRef)).subscribe(() => this.load());
  }

  private load() { this.api.adminReportCase(Number(this.id())).subscribe(k => this.c.set(k)); }

  /** Adds a new message, or replaces an edited / deleted one in place (the same message can arrive twice). */
  private upsert(m: ChatMessage) {
    this.c.update(x => {
      if (!x) return x;
      const i = x.chat.findIndex(o => o.id === m.id);
      const chat = i < 0 ? [...x.chat, m] : x.chat.map((o, j) => (j === i ? m : o));
      return { ...x, chat };
    });
  }

  resolve() {
    if (!this.action) return;
    if (this.action.startsWith('BLOCK') && !confirm(this.i18n.t('admin.blockConfirm'))) return;
    this.busy.set(true);
    this.api.adminResolveReport(Number(this.id()), this.action, this.resolution.trim() || undefined).subscribe({
      next: () => { this.toast.ok('✓'); this.router.navigateByUrl('/admin/reports'); },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  open(fileId: number) {
    this.api.downloadUrl(fileId).subscribe({ next: d => window.open(d.url, '_blank', 'noopener'), error: e => this.toast.err(this.i18n.error(e)) });
  }
}
