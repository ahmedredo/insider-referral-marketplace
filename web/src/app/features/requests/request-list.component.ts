import { Component, DestroyRef, OnInit, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { debounceTime, interval, merge } from 'rxjs';
import { Realtime } from '../../core/realtime.service';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { RequestStatus, RequestView, TERMINAL_STATUSES } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { ReferrerNamePipe, StatusBadgeComponent, SkeletonComponent } from '../../shared/shared';

const ACTIVE: RequestStatus[] = ['REQUESTED', 'UNDER_REVIEW', 'ACCEPTED', 'REFERRED', 'INTERVIEW_SCHEDULED', 'PAID'];

@Component({
  selector: 'app-request-list',
  standalone: true,
  imports: [RouterLink, TranslatePipe, StatusBadgeComponent, ReferrerNamePipe, SkeletonComponent],
  styles: [`.badge.chat { background: var(--brand); color: var(--brand-ink); font-weight: 700; }`],
  template: `
    <main class="container stack">
      <div class="row spread">
        <h1>{{ (isReferrer ? 'nav.incoming' : 'nav.myRequests') | t }}</h1>
        <div class="row">
          <button [class.secondary]="!activeOnly()" (click)="setFilter(true)">{{ 'req.filterActive' | t }}</button>
          <button [class.secondary]="activeOnly()" (click)="setFilter(false)">{{ 'req.filterAll' | t }}</button>
        </div>
      </div>
      @if (items(); as list) {
        @if (list.length === 0) { <div class="empty"><span class="icon" aria-hidden="true">📄</span><span>{{ 'req.none' | t }}</span></div> }
        <div class="stack">
          @for (r of list; track r.id) {
            <a class="card row spread" [routerLink]="['/requests', r.id]" style="color:inherit;text-decoration:none">
              <div class="stack" style="gap:.2rem">
                <strong>{{ r.opportunity.title }}</strong>
                <span class="muted small">
                  {{ r.opportunity.companyName }} ·
                  {{ isReferrer ? r.candidate?.fullName : (r.referrer | refName) }} ·
                  {{ i18n.date(r.createdAt) }}
                </span>
                @if (isReferrer && r.candidate?.cvLabel) {
                  <span><span class="badge" data-tone="muted">📄 {{ r.candidate?.cvLabel }}</span></span>
                }
                @if (isReferrer && r.message) {
                  <span class="small user-text" style="display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden">“{{ r.message }}”</span>
                }
                @if (r.expiresAt) { <span class="small muted">{{ 'req.expires' | t: { t: i18n.date(r.expiresAt) } }}</span> }
              </div>
              <div class="row">
                @if (unread()[r.id]; as n) {
                  <span class="badge chat" [title]="'inbox.unread' | t: { n: n }">💬 {{ n > 99 ? '99+' : n }}</span>
                }
                <span>{{ i18n.money(r.price) }}</span>
                <app-status [status]="r.status" />
              </div>
            </a>
          }
        </div>
      } @else {
        <app-skeleton />
      }
    </main>`,
})
export class RequestListComponent implements OnInit {
  private api = inject(Api);
  i18n = inject(I18n);
  /** /candidate/requests or /referrer/requests: someone with both roles has both lists. */
  isReferrer = inject(ActivatedRoute).snapshot.data['side'] === 'REFERRER';
  activeOnly = signal(true);
  items = signal<RequestView[] | null>(null);

  private realtime = inject(Realtime);
  private destroyRef = inject(DestroyRef);
  /** Unread chat messages per request, on this side only. */
  unread = signal<Record<number, number>>({});

  ngOnInit() {
    this.load();
    this.loadChats();
    merge(this.realtime.chat$, this.realtime.chatRead$, this.realtime.readLocally$, this.realtime.reconnected$, interval(30_000))
      .pipe(debounceTime(300), takeUntilDestroyed(this.destroyRef))
      .subscribe(() => this.loadChats());
  }

  private loadChats() {
    this.api.chats(this.isReferrer ? 'REFERRER' : 'CANDIDATE').subscribe({
      next: l => this.unread.set(Object.fromEntries(l.filter(c => c.unread > 0).map(c => [c.request.id, c.unread]))),
      error: () => {},
    });
  }

  setFilter(active: boolean) { this.activeOnly.set(active); this.load(); }

  load() {
    this.items.set(null);
    // Referrers filter server-side; candidates get all their requests and filter here.
    this.api.requests(this.isReferrer ? 'REFERRER' : 'CANDIDATE', this.isReferrer && this.activeOnly() ? ACTIVE : undefined).subscribe(list =>
      this.items.set(this.activeOnly() ? list.filter(r => !TERMINAL_STATUSES.includes(r.status)) : list));
  }
}
