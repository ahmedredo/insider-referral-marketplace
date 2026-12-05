import { Component, ElementRef, OnInit, ViewChild, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { Commission, CommissionStatus, Payment, PaymentStatus, PayoutMode } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast } from '../../shared/shared';

/**
 * Admin money desk (spec 11): confirm Via-platform payments, record payouts to referrers,
 * confirm Direct-mode commission transfers.
 */
@Component({
  selector: 'app-admin-payments',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe],
  template: `
    <main class="container stack">
      <h1>{{ 'admin.paymentsTitle' | t }}</h1>
      <div class="row">
        @for (t of tabs; track t.key) {
          <button [class.secondary]="tab() !== t.key" (click)="select(t.key)">{{ t.label | t }}</button>
        }
      </div>
      <p class="muted small">{{ 'admin.tab.' + tab() + '.hint' | t }}</p>

      @if (tab() === 'commissions') {
        <div class="row">
          <select [(ngModel)]="commissionStatus" (ngModelChange)="load()" name="cs">
            @for (s of commissionStatuses; track s) { <option [value]="s">{{ 'comm.status.' + s | t }}</option> }
          </select>
        </div>
        @if (commissions().length === 0) { <div class="empty"><span class="icon" aria-hidden="true">📭</span><span>{{ 'common.empty' | t }}</span></div> }
        <div class="card" style="overflow-x:auto"><table><tbody>
          @for (c of commissions(); track c.id) {
            <tr>
              <td><strong>{{ i18n.money(c.amount) }}</strong></td>
              <td><a [routerLink]="['/requests', c.requestId]">#{{ c.requestId }}</a></td>
              <td class="small muted">{{ 'comm.dueBy' | t: { t: i18n.date(c.dueAt) } }}
                @if (c.overdue) { <span class="badge" data-tone="bad">{{ 'comm.overdue' | t }}</span> }</td>
              <td>@if (c.proofFileId) { <button class="link" (click)="open(c.proofFileId)">{{ 'admin.proof' | t }} ↗</button> }</td>
              <td>
                @if (c.status === 'PROOF_REJECTED' && c.rejectReason) { <div class="small muted" style="max-width:260px">{{ 'admin.rejectedBecause' | t: { reason: c.rejectReason } }}</div> }
                <div class="row" style="gap:.4rem">
                  @if (c.status !== 'CONFIRMED') { <button (click)="confirmCommission(c)">{{ 'admin.confirmReceived' | t }}</button> }
                  @if (c.status === 'PROOF_UPLOADED') { <button class="secondary" style="color:var(--bad)" (click)="askReject(c)">{{ 'admin.rejectProof' | t }}</button> }
                </div>
              </td>
            </tr>
          }
        </tbody></table></div>
      } @else {
        @if (payments().length === 0) { <div class="empty"><span class="icon" aria-hidden="true">📭</span><span>{{ 'common.empty' | t }}</span></div> }
        <div class="card" style="overflow-x:auto"><table><tbody>
          @for (p of payments(); track p.id) {
            <tr>
              <td><strong>{{ i18n.money(p.amount) }}</strong><div class="small muted">{{ 'payout.' + p.mode | t }}</div></td>
              <td><a [routerLink]="['/requests', p.requestId]">#{{ p.requestId }}</a></td>
              <td class="small">{{ 'pay.status.' + p.status | t }}<div class="muted">{{ i18n.date(p.paidMarkedAt || p.confirmedAt || p.dueAt) }}</div></td>
              <td class="small">{{ 'pay.net' | t }}: {{ i18n.money(p.referrerNet) }}
                @if (p.instructions?.payTo) { <div class="muted" dir="ltr">→ {{ p.instructions!.payTo }}@if (p.instructions!.payToName) { · {{ p.instructions!.payToName }} }</div> }</td>
              <td>
                @if (tab() === 'toConfirm') { <button (click)="confirmPayment(p)">{{ 'admin.confirmReceived' | t }}</button> }
                @if (tab() === 'payouts') {
                  <div class="row">
                    <input [(ngModel)]="refs[p.id]" [name]="'ref' + p.id" [placeholder]="'admin.payoutRef' | t" dir="ltr" style="width:160px">
                    <button (click)="payout(p)" [disabled]="!refs[p.id]?.trim()">{{ 'admin.markPayout' | t }}</button>
                  </div>
                }
              </td>
            </tr>
          }
        </tbody></table></div>
      }

      <dialog #rejectDlg>
        <form class="stack" (ngSubmit)="rejectCommission()">
          <div>
            <h2>{{ 'admin.rejectProofTitle' | t }}</h2>
            @if (rejecting(); as c) { <p class="muted small" style="margin:0">{{ 'admin.rejectProofIntro' | t: { amount: i18n.money(c.amount) } }}</p> }
          </div>
          <label>{{ 'admin.rejectReason' | t }}
            <textarea name="reason" [(ngModel)]="rejectReason" maxlength="500" rows="3" required [placeholder]="'admin.rejectProofPlaceholder' | t"></textarea>
            <span class="muted small" style="font-weight:400">{{ 'admin.rejectProofHint' | t }}</span>
          </label>
          <div class="row">
            <button type="submit" class="danger" [disabled]="!rejectReason.trim()">{{ 'admin.rejectProof' | t }}</button>
            <button type="button" class="secondary" (click)="rejectDlg.close()">{{ 'common.cancel' | t }}</button>
          </div>
        </form>
      </dialog>
    </main>`,
})
export class AdminPaymentsComponent implements OnInit {
  private api = inject(Api);
  private toast = inject(Toast);
  i18n = inject(I18n);

  tabs = [
    { key: 'toConfirm', label: 'admin.tab.toConfirm' },
    { key: 'payouts', label: 'admin.tab.payouts' },
    { key: 'commissions', label: 'admin.tab.commissions' },
    { key: 'all', label: 'admin.tab.all' },
  ] as const;
  tab = signal<'toConfirm' | 'payouts' | 'commissions' | 'all'>('toConfirm');
  payments = signal<Payment[]>([]);
  commissions = signal<Commission[]>([]);
  commissionStatuses: CommissionStatus[] = ['PROOF_UPLOADED', 'PENDING', 'PROOF_REJECTED', 'CONFIRMED'];
  @ViewChild('rejectDlg') rejectDlg!: ElementRef<HTMLDialogElement>;
  rejecting = signal<Commission | null>(null);
  rejectReason = '';
  commissionStatus: CommissionStatus = 'PROOF_UPLOADED';
  refs: Record<number, string> = {};

  private route = inject(ActivatedRoute);

  ngOnInit() {
    // the dashboard links straight to a queue: ?tab=payouts, ?tab=commissions (proofs to check first)
    const t = this.route.snapshot.queryParamMap.get('tab');
    if (t === 'toConfirm' || t === 'payouts' || t === 'commissions' || t === 'all') this.tab.set(t);
    this.load();
  }

  select(t: 'toConfirm' | 'payouts' | 'commissions' | 'all') { this.tab.set(t); this.load(); }

  load() {
    const t = this.tab();
    if (t === 'commissions') { this.api.adminCommissions(this.commissionStatus).subscribe(l => this.commissions.set(l)); return; }
    const filter: [PaymentStatus | undefined, PayoutMode | undefined] =
      t === 'toConfirm' ? ['MARKED_PAID', 'PLATFORM'] : t === 'payouts' ? ['CONFIRMED', 'PLATFORM'] : [undefined, undefined];
    this.api.adminPayments(filter[0], filter[1]).subscribe(l => this.payments.set(l));
  }

  confirmPayment(p: Payment) {
    if (!confirm(this.i18n.t('admin.confirmPaymentQ', { amount: p.amount }))) return;
    this.api.adminConfirmPayment(p.id).subscribe({ next: () => { this.toast.ok('✓'); this.load(); }, error: e => this.toast.err(this.i18n.error(e)) });
  }

  payout(p: Payment) {
    this.api.adminPayout(p.id, this.refs[p.id].trim()).subscribe({ next: () => { this.toast.ok('✓'); this.load(); }, error: e => this.toast.err(this.i18n.error(e)) });
  }

  confirmCommission(c: Commission) {
    if (!confirm(this.i18n.t('admin.confirmPaymentQ', { amount: c.amount }))) return;
    this.api.adminConfirmCommission(c.id).subscribe({ next: () => { this.toast.ok('✓'); this.load(); }, error: e => this.toast.err(this.i18n.error(e)) });
  }

  askReject(c: Commission) {
    this.rejecting.set(c);
    this.rejectReason = '';
    this.rejectDlg.nativeElement.showModal();
  }

  /** The referrer is told why and can't post new jobs until they upload a new proof. */
  rejectCommission() {
    const c = this.rejecting();
    const reason = this.rejectReason.trim();
    if (!c || !reason) return;
    this.api.adminRejectCommission(c.id, reason).subscribe({
      next: () => { this.rejectDlg.nativeElement.close(); this.toast.ok(this.i18n.t('admin.proofRejected')); this.load(); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  open(fileId: number) {
    this.api.downloadUrl(fileId).subscribe({ next: d => window.open(d.url, '_blank', 'noopener'), error: e => this.toast.err(this.i18n.error(e)) });
  }
}
