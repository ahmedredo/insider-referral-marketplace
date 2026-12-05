import { Component, OnInit, computed, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Api } from '../../core/api.service';
import { Proof, RequestStatus } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast } from '../../shared/shared';

const INTERVIEW_OR_LATER: RequestStatus[] = ['INTERVIEW_SCHEDULED', 'PAID', 'COMPLETED'];

/** Spec 6.6: proofs shown to both parties (and to admins in disputes). */
@Component({
  selector: 'app-proofs-panel',
  standalone: true,
  imports: [FormsModule, TranslatePipe],
  template: `
    <section class="card stack">
      <h3>{{ 'proof.title' | t }}</h3>
      @if (proofs().length === 0) { <p class="muted small">{{ 'proof.none' | t }}</p> }
      @for (p of proofs(); track p.id) {
        <div class="row spread small">
          <span><strong>{{ 'proof.type.' + p.type | t }}</strong> · {{ (p.mine ? 'chat.you' : 'actor.' + p.uploadedByRole) | t }} · {{ i18n.date(p.createdAt) }}</span>
          <button class="link" (click)="open(p.fileId)">{{ 'common.view' | t }} ↗</button>
        </div>
      }
      @if (allowedTypes().length > 0 && canAdd()) {
        <div class="row">
          <select [(ngModel)]="type" name="type">
            @for (t of allowedTypes(); track t) { <option [value]="t">{{ 'proof.type.' + t | t }}</option> }
          </select>
          <label class="btn secondary" style="cursor:pointer">
            + {{ 'proof.add' | t }}
            <input type="file" accept="image/png,image/jpeg,image/webp,application/pdf" hidden (change)="add($event)">
          </label>
        </div>
      }
    </section>`,
})
export class ProofsPanelComponent implements OnInit {
  requestId = input.required<number>();
  status = input.required<RequestStatus>();
  canAdd = input(true);

  private api = inject(Api);
  private toast = inject(Toast);
  i18n = inject(I18n);
  proofs = signal<Proof[]>([]);
  type: 'REFERRAL' | 'INTERVIEW' = 'INTERVIEW';

  allowedTypes = computed(() => {
    const s = this.status();
    const out: ('REFERRAL' | 'INTERVIEW')[] = [];
    // "Sent to HR" needs no proof: only the interview invitation can be added (older referral proofs still show)
    if (INTERVIEW_OR_LATER.includes(s)) out.push('INTERVIEW');
    return out;
  });

  ngOnInit() { this.reload(); }
  reload() { this.api.proofs(this.requestId()).subscribe(p => this.proofs.set(p)); }

  add(ev: Event) {
    const input = ev.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    const type = this.allowedTypes().includes(this.type) ? this.type : this.allowedTypes()[0];
    this.api.upload('PROOF', file).subscribe({
      next: f => this.api.addProof(this.requestId(), type, f.id).subscribe({
        next: () => { this.toast.ok(this.i18n.t('proof.added')); this.reload(); },
        error: e => this.toast.err(this.i18n.error(e)),
      }),
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  open(fileId: number) {
    this.api.downloadUrl(fileId).subscribe({ next: d => window.open(d.url, '_blank', 'noopener'), error: e => this.toast.err(this.i18n.error(e)) });
  }
}
