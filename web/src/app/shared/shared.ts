import { Component, Injectable, Pipe, PipeTransform, computed, inject, input, signal } from '@angular/core';
import { PublicReferrer, RequestStatus } from '../core/api.models';
import { I18n, TranslatePipe } from '../core/i18n/i18n.service';

export const ROLE_CATEGORIES = ['SOFTWARE_ENGINEER', 'BACKEND', 'FRONTEND', 'MOBILE', 'DATA', 'DEVOPS', 'QA',
  'PRODUCT', 'DESIGN', 'MARKETING', 'SALES', 'FINANCE', 'HR', 'OTHER'];
export const SENIORITIES = ['INTERN', 'JUNIOR', 'MID', 'SENIOR', 'LEAD'];

/** Small toast queue for success / error feedback. */
@Injectable({ providedIn: 'root' })
export class Toast {
  readonly items = signal<{ id: number; text: string; kind: 'ok' | 'err' }[]>([]);
  private seq = 0;
  ok(text: string) { this.push(text, 'ok'); }
  err(text: string) { this.push(text, 'err'); }
  private push(text: string, kind: 'ok' | 'err') {
    const id = ++this.seq;
    this.items.update(l => [...l, { id, text, kind }]);
    setTimeout(() => this.items.update(l => l.filter(x => x.id !== id)), 4500);
  }
}

@Component({
  selector: 'app-toasts',
  standalone: true,
  template: `
    <div class="toasts" aria-live="polite">
      @for (t of toast.items(); track t.id) {
        <div class="toast" [class.err]="t.kind === 'err'">{{ t.text }}</div>
      }
    </div>`,
})
export class ToastsComponent {
  toast = inject(Toast);
}

const STATUS_TONE: Record<RequestStatus, string> = {
  REQUESTED: 'info', UNDER_REVIEW: 'info', ACCEPTED: 'good', REFERRED: 'good', INTERVIEW_SCHEDULED: 'good',
  PAID: 'good', COMPLETED: 'good', REJECTED: 'bad', EXPIRED: 'muted', CLOSED_BY_REFERRER: 'muted',
  OPPORTUNITY_DELETED: 'muted', NOT_SELECTED: 'muted', CANCELLED: 'muted',
};

@Component({
  selector: 'app-status',
  standalone: true,
  imports: [TranslatePipe],
  template: `<span class="badge" [attr.data-tone]="tone()">{{ 'status.' + status() | t }}</span>`,
})
export class StatusBadgeComponent {
  status = input.required<RequestStatus>();
  tone = computed(() => STATUS_TONE[this.status()]);
}

/** Loading placeholder: shimmering cards shaped like the content that is coming. */
@Component({
  selector: 'app-skeleton',
  standalone: true,
  styles: [`.sk { display: flex; flex-direction: column; gap: .75rem; } .card { display: flex; flex-direction: column; gap: .55rem; }`],
  template: `
    <div class="sk" role="status" aria-live="polite" [attr.aria-label]="'Loading'">
      @for (c of cardsArr(); track $index) {
        <div class="card">
          <span class="skeleton" style="width:45%;height:1.05rem"></span>
          <span class="skeleton" style="width:80%"></span>
          <span class="skeleton" style="width:60%"></span>
        </div>
      }
    </div>`,
})
export class SkeletonComponent {
  cards = input(3);
  cardsArr = computed(() => Array.from({ length: this.cards() }));
}

/** Referrer track record line: "35 referrals · 22 reached interview · ★4.8". */
@Component({
  selector: 'app-track',
  standalone: true,
  imports: [TranslatePipe],
  template: `
    <span class="muted small">
      {{ 'opp.track' | t: { referred: stats().referralsSent, interviews: stats().reachedInterview } }}
      ·
      @if (stats().averageRating) { ★{{ stats().averageRating!.toFixed(1) }} ({{ stats().ratingCount }}) }
      @else { {{ 'opp.noRating' | t }} }
    </span>`,
})
export class TrackRecordComponent {
  stats = input.required<{ referralsSent: number; reachedInterview: number; averageRating?: number; ratingCount: number }>();
}

/** Localized referrer label: anonymous referrers show "Anonymous · <role>" in the UI language. */
@Pipe({ name: 'refName', pure: false, standalone: true })
export class ReferrerNamePipe implements PipeTransform {
  private i18n = inject(I18n);
  transform(r?: PublicReferrer | null): string {
    if (!r) return '';
    if (!r.anonymous) return r.displayName;
    // anonymous: their nickname ("Ginger Cat"); older profiles without one show "Anonymous · role"
    return r.displayName && !r.displayName.startsWith('Anonymous ') ? r.displayName : `${this.i18n.t('opp.anonymous')} · ${r.roleTitle ?? ''}`;
  }
}
