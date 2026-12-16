import { Component, OnInit, computed, inject, signal } from '@angular/core';
import { RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { Commission } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast } from '../../shared/shared';
import { InstapayBoxComponent } from '../../shared/instapay-box.component';

/**
 * Direct mode: what the referrer owes the platform (spec 8). A commission with no proof, or a proof the admin didn't
 * accept (with the reason), stops new posts; a proof waiting for review doesn't.
 */
@Component({
  selector: 'app-commissions',
  standalone: true,
  imports: [RouterLink, TranslatePipe, InstapayBoxComponent],
  template: `
    <main class="container stack">
      <h1>{{ 'comm.title' | t }}</h1>
      <p class="muted">{{ 'comm.text' | t }}</p>
      @if (overdue() > 0) { <div class="notice bad">{{ 'comm.overdueBlock' | t }}</div> }
      @if (payTo(); as how) { <app-instapay-box [how]="how" intro="comm.payTo" /> }
      @if (items().length === 0) { <div class="empty"><span class="icon" aria-hidden="true">📭</span><span>{{ 'common.empty' | t }}</span></div> }
      @if (rejected().length > 0) {
        <div class="notice bad" role="alert">
          <strong>{{ 'comm.postingPaused' | t }}</strong>
          <div class="small">{{ 'comm.rejectedNext' | t }}</div>
        </div>
      }
      @for (c of items(); track c.id) {
        <article class="card stack" style="gap:.75rem" [style.border-color]="c.status === 'PROOF_REJECTED' ? 'var(--bad)' : null">
          <div class="row spread">
            <div class="stack" style="gap:.2rem">
              <strong>{{ i18n.money(c.amount) }}</strong>
              <a class="small" [routerLink]="['/requests', c.requestId]">{{ 'comm.request' | t: { id: c.requestId } }}</a>
              <span class="small muted">{{ 'comm.dueBy' | t: { t: i18n.date(c.dueAt) } }}</span>
            </div>
            <div class="row">
              <span class="badge" [attr.data-tone]="tone(c)">
                {{ (c.overdue && c.status !== 'PROOF_REJECTED' ? 'comm.overdue' : 'comm.status.' + c.status) | t }}
              </span>
              @if (c.status !== 'CONFIRMED') {
                <label class="btn" [class.secondary]="c.status === 'PROOF_UPLOADED'" style="cursor:pointer">
                  {{ (c.status === 'PROOF_UPLOADED' ? 'comm.replaceProof' : c.status === 'PROOF_REJECTED' ? 'comm.uploadNew' : 'comm.uploadProof') | t }}
                  <input type="file" accept="image/png,image/jpeg,image/webp,application/pdf" hidden (change)="upload(c, $event)">
                </label>
              }
            </div>
          </div>
          @if (c.status === 'PROOF_REJECTED') {
            <div class="notice bad" style="margin:0">
              <div class="small" style="font-weight:600">{{ 'comm.rejectedWhy' | t }}</div>
              <div>{{ c.rejectReason }}</div>
            </div>
          }
          @if (c.status === 'PROOF_UPLOADED') { <span class="small muted">{{ 'comm.reviewingCanPost' | t }}</span> }
        </article>
      }
    </main>`,
})
export class CommissionsComponent implements OnInit {
  private api = inject(Api);
  private toast = inject(Toast);
  i18n = inject(I18n);
  items = signal<Commission[]>([]);
  overdue = computed(() => this.items().filter(c => c.overdue && c.status === 'PENDING').length);
  rejected = computed(() => this.items().filter(c => c.status === 'PROOF_REJECTED'));
  /** Our InstaPay, shown once above the list while anything is still to pay. */
  payTo = computed(() => this.items().find(c => c.instructions)?.instructions);

  tone(c: Commission) {
    if (c.status === 'PROOF_REJECTED' || (c.overdue && c.status === 'PENDING')) return 'bad';
    return c.status === 'CONFIRMED' ? 'good' : c.status === 'PROOF_UPLOADED' ? 'info' : 'warn';
  }

  ngOnInit() { this.load(); }
  load() { this.api.myCommissions().subscribe(l => this.items.set(l)); }

  upload(c: Commission, ev: Event) {
    const input = ev.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    this.api.upload('PROOF', file).subscribe({
      next: f => this.api.uploadCommissionProof(c.id, f.id).subscribe({
        next: () => { this.toast.ok(this.i18n.t('comm.proofSent')); this.load(); },
        error: e => this.toast.err(this.i18n.error(e)),
      }),
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }
}
