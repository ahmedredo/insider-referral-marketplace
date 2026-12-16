import { HttpErrorResponse } from '@angular/common/http';
import { Component, OnInit, inject, input, output, signal } from '@angular/core';
import { Api } from '../../core/api.service';
import { Payment } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast } from '../../shared/shared';
import { InstapayBoxComponent } from '../../shared/instapay-box.component';

/** Spec 8 payment step, per viewer: the candidate sees where to pay, the referrer sees their net. */
@Component({
  selector: 'app-payment-panel',
  standalone: true,
  imports: [TranslatePipe, InstapayBoxComponent],
  template: `
    @if (payment(); as p) {
      <section class="card stack">
        <div class="row spread">
          <h3>{{ 'pay.title' | t }}</h3>
          <span class="badge" [attr.data-tone]="p.status === 'DUE' ? 'bad' : p.status === 'MARKED_PAID' ? 'info' : 'good'">
            {{ 'pay.status.' + p.status | t }}
          </span>
        </div>
        <div class="row spread"><span class="muted">{{ 'pay.amount' | t }}</span><strong>{{ i18n.money(p.amount) }}</strong></div>
        <div class="row spread small"><span class="muted">{{ 'pay.mode' | t }}</span><span>{{ 'payout.' + p.mode | t }}</span></div>

        @if (role() === 'CANDIDATE') {
          @if (p.status === 'DUE' && p.instructions) {
            <app-instapay-box [how]="p.instructions" [intro]="p.mode === 'DIRECT' ? 'pay.payReferrer' : 'pay.payPlatform'" />
            <span class="small">{{ 'pay.afterTransfer' | t }}</span>
            <label class="btn" style="cursor:pointer;align-self:flex-start">
              {{ 'pay.uploadScreenshot' | t }}
              <input type="file" accept="image/png,image/jpeg,image/webp,application/pdf" hidden (change)="markPaid($event)" [disabled]="busy()">
            </label>
          }
          @if (p.status === 'MARKED_PAID') { <p class="notice">{{ 'pay.waitingConfirm' | t }}</p> }
          @if (p.status === 'CONFIRMED' || p.status === 'PAYOUT_SENT') { <p class="notice good">{{ 'pay.thanks' | t }}</p> }
        } @else {
          @if (p.referrerNet != null) {
            <div class="row spread small"><span class="muted">{{ 'pay.commission' | t: { pct: p.commissionPct } }}</span><span>{{ i18n.money(p.commissionAmount) }}</span></div>
            <div class="row spread"><span class="muted">{{ 'pay.net' | t }}</span><strong>{{ i18n.money(p.referrerNet) }}</strong></div>
          }
          @if (p.status === 'MARKED_PAID') { <p class="notice">{{ 'pay.candidateMarked' | t }}</p> }
          @if (p.mode === 'DIRECT' && (p.status === 'DUE' || p.status === 'MARKED_PAID')) {
            <div class="row">
              <button (click)="confirm()" [disabled]="busy()">{{ 'pay.confirmReceived' | t }}</button>
              @if (p.status === 'DUE') { <button class="secondary" (click)="remind()" [disabled]="busy()">{{ 'pay.remind' | t }}</button> }
            </div>
          }
          @if (p.mode === 'PLATFORM' && p.status === 'DUE') {
            <div><button class="secondary" (click)="remind()" [disabled]="busy()">{{ 'pay.remind' | t }}</button></div>
          }
          @if (p.mode === 'PLATFORM' && p.status === 'CONFIRMED') { <p class="notice">{{ 'pay.payoutPending' | t }}</p> }
          @if (p.status === 'PAYOUT_SENT') { <p class="notice good">{{ 'pay.payoutSent' | t: { ref: p.payoutReference } }}</p> }
          @if (p.mode === 'DIRECT' && p.status === 'CONFIRMED') { <p class="notice good">{{ 'pay.commissionCreated' | t }}</p> }
        }
      </section>
    }`,
})
export class PaymentPanelComponent implements OnInit {
  requestId = input.required<number>();
  role = input.required<'CANDIDATE' | 'REFERRER' | 'ADMIN'>();
  changed = output<void>();

  private api = inject(Api);
  private toast = inject(Toast);
  i18n = inject(I18n);
  payment = signal<Payment | null>(null);
  busy = signal(false);

  ngOnInit() { this.load(); }

  load() {
    this.api.payment(this.requestId()).subscribe({
      next: p => this.payment.set(p),
      error: (e: HttpErrorResponse) => { if (e.status !== 404) this.toast.err(this.i18n.error(e)); },
    });
  }

  markPaid(ev: Event) {
    const input = ev.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    this.busy.set(true);
    this.api.upload('PROOF', file).subscribe({
      next: f => this.api.markPaid(this.requestId(), f.id).subscribe(this.done('pay.markedToast')),
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  confirm() {
    if (!confirm(this.i18n.t('pay.confirmQuestion'))) return;
    this.busy.set(true);
    this.api.confirmPaymentReceived(this.requestId()).subscribe(this.done('pay.confirmedToast', true));
  }

  remind() {
    this.busy.set(true);
    this.api.remindCandidate(this.requestId()).subscribe(this.done('pay.remindedToast'));
  }

  private done(okKey: string, statusChanged = false) {
    return {
      next: (p: Payment) => {
        this.payment.set(p);
        this.busy.set(false);
        this.toast.ok(this.i18n.t(okKey));
        if (statusChanged) this.changed.emit();
      },
      error: (e: unknown) => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    };
  }
}
