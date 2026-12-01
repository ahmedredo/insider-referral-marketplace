import { Component, OnInit, computed, inject, signal } from '@angular/core';
import { RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { Commission } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast } from '../../shared/shared';

/** Direct mode: what the referrer owes the platform (spec 8). Overdue commission blocks accepting. */
@Component({
  selector: 'app-commissions',
  standalone: true,
  imports: [RouterLink, TranslatePipe],
  template: `
    <main class="container stack">
      <h1>{{ 'comm.title' | t }}</h1>
      <p class="muted">{{ 'comm.text' | t }}</p>
      @if (overdue() > 0) { <div class="notice bad">{{ 'comm.overdueBlock' | t }}</div> }
      @if (items().length === 0) { <div class="empty"><span class="icon" aria-hidden="true">📭</span><span>{{ 'common.empty' | t }}</span></div> }
      @for (c of items(); track c.id) {
        <article class="card row spread">
          <div class="stack" style="gap:.2rem">
            <strong>{{ i18n.money(c.amount) }}</strong>
            <a class="small" [routerLink]="['/requests', c.requestId]">{{ 'comm.request' | t: { id: c.requestId } }}</a>
            <span class="small muted">{{ 'comm.dueBy' | t: { t: i18n.date(c.dueAt) } }}</span>
          </div>
          <div class="row">
            <span class="badge" [attr.data-tone]="c.overdue ? 'bad' : c.status === 'CONFIRMED' ? 'good' : 'info'">
              {{ (c.overdue ? 'comm.overdue' : 'comm.status.' + c.status) | t }}
            </span>
            @if (c.status !== 'CONFIRMED') {
              <label class="btn secondary" style="cursor:pointer">
                {{ (c.status === 'PROOF_UPLOADED' ? 'comm.replaceProof' : 'comm.uploadProof') | t }}
                <input type="file" accept="image/png,image/jpeg,image/webp,application/pdf" hidden (change)="upload(c, $event)">
              </label>
            }
          </div>
        </article>
      }
    </main>`,
})
export class CommissionsComponent implements OnInit {
  private api = inject(Api);
  private toast = inject(Toast);
  i18n = inject(I18n);
  items = signal<Commission[]>([]);
  overdue = computed(() => this.items().filter(c => c.overdue).length);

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
