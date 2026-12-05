import { Component, OnInit, computed, inject, input, signal } from '@angular/core';
import { RouterLink } from '@angular/router';
import { Api } from '../core/api.service';
import { Commission, ReferrerProfile } from '../core/api.models';
import { I18n, TranslatePipe } from '../core/i18n/i18n.service';

type Hold = { kind: 'rejected' | 'unpaid' | 'payout'; commission?: Commission };

/**
 * Where a referrer posts or joins a job: says up front what stops them, with the one link that fixes it. A proof the
 * admin didn't accept (with the reason), a commission with no proof, or (when paid directly) missing InstaPay details.
 * A proof waiting for review never stops anyone. The server checks the same rules in this order.
 */
@Component({
  selector: 'app-posting-hold',
  standalone: true,
  imports: [RouterLink, TranslatePipe],
  template: `
    @if (hold(); as h) {
      <div class="hold" [attr.data-tone]="h.kind === 'rejected' ? 'bad' : 'warn'" role="status">
        <span class="hold-icon" aria-hidden="true">{{ h.kind === 'rejected' ? '!' : h.kind === 'unpaid' ? '🔒' : '₤' }}</span>
        <div class="stack" style="gap:.2rem;flex:1;min-width:200px">
          <strong>{{ 'hold.' + h.kind + '.title' | t }}</strong>
          <span class="small">{{ 'hold.' + h.kind + '.text' | t: { amount: h.commission ? i18n.money(h.commission.amount) : '', reason: h.commission?.rejectReason ?? '' } }}</span>
        </div>
        <a class="btn" [routerLink]="h.kind === 'payout' ? '/referrer/profile' : '/referrer/commissions'">{{ 'hold.' + h.kind + '.action' | t }}</a>
      </div>
    }`,
  styles: [`
    .hold { display: flex; flex-wrap: wrap; align-items: center; gap: .9rem; padding: 1rem 1.1rem; border-radius: var(--radius);
      border: 1px solid color-mix(in srgb, var(--warn) 35%, transparent); background: var(--warn-soft); }
    .hold[data-tone=bad] { border-color: color-mix(in srgb, var(--bad) 35%, transparent); background: var(--bad-soft); }
    .hold-icon { width: 2.4rem; height: 2.4rem; border-radius: 50%; display: grid; place-items: center; font-weight: 800;
      background: color-mix(in srgb, var(--warn) 18%, transparent); color: var(--warn); flex: none; }
    .hold[data-tone=bad] .hold-icon { background: color-mix(in srgb, var(--bad) 18%, transparent); color: var(--bad); }
  `],
})
export class PostingHoldComponent implements OnInit {
  private api = inject(Api);
  i18n = inject(I18n);
  /** A profile the page already loaded (saves a request). */
  profile = input<ReferrerProfile | null>(null);
  private loadedProfile = signal<ReferrerProfile | null>(null);
  private commissions = signal<Commission[]>([]);

  hold = computed<Hold | null>(() => {
    const list = this.commissions();
    const rejected = list.find(c => c.status === 'PROOF_REJECTED');
    if (rejected) return { kind: 'rejected', commission: rejected };
    const unpaid = list.find(c => c.status === 'PENDING');
    if (unpaid) return { kind: 'unpaid', commission: unpaid };
    const p = this.profile() ?? this.loadedProfile();
    if (p?.payoutMode === 'DIRECT' && (!p.instapayNumber?.trim() || !p.instapayName?.trim())) return { kind: 'payout' };
    return null;
  });

  ngOnInit() {
    this.api.myCommissions().subscribe({ next: l => this.commissions.set(l), error: () => {} });
    if (!this.profile()) this.api.referrerProfile().subscribe({ next: p => this.loadedProfile.set(p), error: () => {} });
  }
}
