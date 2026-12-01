import { Component, DestroyRef, OnInit, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { RouterLink } from '@angular/router';
import { debounceTime, interval, merge } from 'rxjs';
import { Api } from '../../core/api.service';
import { ChatSummary } from '../../core/api.models';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Realtime } from '../../core/realtime.service';
import { ReferrerNamePipe, StatusBadgeComponent, SkeletonComponent } from '../../shared/shared';

/** Every conversation on the side the user acts as, newest activity first, with unread counts. */
@Component({
  selector: 'app-chat-inbox',
  standalone: true,
  imports: [RouterLink, TranslatePipe, ReferrerNamePipe, StatusBadgeComponent, SkeletonComponent],
  styles: [`
    .conv { display: flex; gap: .75rem; align-items: center; color: inherit; text-decoration: none; }
    .conv.unread strong, .conv.unread .preview { font-weight: 700; color: var(--text); }
    .body { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: .15rem; }
    .preview { color: var(--muted); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; font-size: .9rem; }
    .side { display: flex; flex-direction: column; align-items: flex-end; gap: .3rem; flex: none; }
    .count { background: var(--brand); color: var(--brand-ink); border-radius: 999px; font-size: .75rem; padding: 0 .5rem; min-width: 1.4rem; text-align: center; }
  `],
  template: `
    <main class="container stack">
      <h1>{{ 'inbox.title' | t }}</h1>
      @if (items(); as list) {
        @if (list.length === 0) { <div class="empty"><span class="icon" aria-hidden="true">💬</span><span>{{ 'inbox.empty' | t }}</span></div> }
        <div class="stack">
          @for (c of list; track c.request.id) {
            <a class="card conv" [class.unread]="c.unread > 0" [routerLink]="['/requests', c.request.id]">
              <div class="body">
                <strong>{{ c.request.opportunity.title }}</strong>
                <span class="muted small">
                  @if (both) { <span class="badge" data-tone="muted">{{ 'mode.' + c.side | t }}</span> }
                  {{ c.request.opportunity.companyName }} ·
                  {{ c.side === 'REFERRER' ? c.request.candidate?.fullName : (c.request.referrer | refName) }}
                </span>
                <span class="preview user-text">
                  @if (c.lastMessage; as m) {
                    @if (m.mine) { {{ 'chat.you' | t }}: }
                    @if (m.deleted) { {{ 'chat.deleted' | t }} }
                    @else if (m.body) { {{ m.body }} }
                    @else { 📎 {{ 'chat.attachment' | t }} }
                  } @else {
                    {{ 'inbox.noMessages' | t }}
                  }
                </span>
              </div>
              <div class="side">
                @if (c.lastMessage) { <span class="muted small">{{ i18n.date(c.lastMessage.createdAt) }}</span> }
                @if (c.unread > 0) { <span class="count" [title]="'inbox.unread' | t: { n: c.unread }">{{ c.unread }}</span> }
                @else { <app-status [status]="c.request.status" /> }
              </div>
            </a>
          }
        </div>
      } @else {
        <app-skeleton />
      }
    </main>`,
})
export class ChatInboxComponent implements OnInit {
  private api = inject(Api);
  private realtime = inject(Realtime);
  private destroyRef = inject(DestroyRef);
  i18n = inject(I18n);
  private auth = inject(AuthService);
  /** Holds both roles: label each conversation with its side. */
  both = this.auth.holds('CANDIDATE') && this.auth.holds('REFERRER');
  items = signal<ChatSummary[] | null>(null);

  ngOnInit() {
    this.load();
    // live: new messages, read receipts, and a slow poll for anything missed
    merge(this.realtime.chat$, this.realtime.chatRead$, this.realtime.reconnected$, interval(30_000))
      .pipe(debounceTime(300), takeUntilDestroyed(this.destroyRef))
      .subscribe(() => this.load());
  }

  private load() {
    this.api.chats().subscribe({ next: l => this.items.set(l), error: () => this.items.set(this.items() ?? []) });
  }
}
