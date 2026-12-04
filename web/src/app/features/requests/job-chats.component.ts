import { Component, inject, input } from '@angular/core';
import { RouterLink } from '@angular/router';
import { ChatSummary } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { AvatarComponent } from '../../shared/avatar.component';
import { ReferrerNamePipe, StatusBadgeComponent } from '../../shared/shared';

/**
 * The conversations of one job, inside that job: a referrer's chats with the candidates on one of their posts, or a
 * job seeker's chat with the referrer they asked. Each row opens the request, where the chat is. Chats are loaded
 * for one side only (`as`), so a referrer's conversations never mix with the ones they have as a job seeker.
 */
@Component({
  selector: 'app-job-chats',
  standalone: true,
  imports: [RouterLink, TranslatePipe, ReferrerNamePipe, StatusBadgeComponent, AvatarComponent],
  styles: [`
    .conv { display: flex; gap: .75rem; align-items: center; color: inherit; text-decoration: none; padding: .65rem .25rem;
      border-radius: var(--radius-sm); }
    .conv:hover { background: var(--surface-2); text-decoration: none; }
    .conv + .conv { border-top: 1px solid var(--line); }
    .conv.unread .name, .conv.unread .preview { font-weight: 700; color: var(--text); }
    .body { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: .1rem; }
    .preview { color: var(--muted); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; font-size: .9rem; }
    .end { display: flex; flex-direction: column; align-items: flex-end; gap: .3rem; flex: none; }
    .count { background: var(--brand); color: var(--brand-ink); border-radius: 999px; font-size: .75rem; font-weight: 700;
      padding: .05rem .5rem; min-width: 1.4rem; text-align: center; }
  `],
  template: `
    @for (c of chats(); track c.request.id) {
      @let name = c.side === 'REFERRER' ? (c.request.candidate?.fullName ?? ('actor.CANDIDATE' | t)) : (c.request.referrer | refName);
      <a class="conv" [class.unread]="c.unread > 0" [routerLink]="['/requests', c.request.id]">
        <app-avatar [fileId]="c.side === 'REFERRER' ? c.request.candidate?.photoFileId : c.request.referrer.photoFileId"
                    [alt]="name" [fallback]="name.charAt(0) || '?'" [size]="40" />
        <div class="body">
          <span class="name">{{ name }}</span>
          <span class="preview user-text">
            @if (c.lastMessage; as m) {
              @if (m.mine) { {{ 'chat.you' | t }}: }
              @if (m.deleted) { {{ 'chat.deleted' | t }} }
              @else if (m.body) { {{ m.body }} }
              @else { 📎 {{ 'chat.attachment' | t }} }
            } @else {
              <em>{{ (c.side === 'REFERRER' ? 'jc.sayHi' : 'inbox.noMessages') | t }}</em>
            }
          </span>
        </div>
        <div class="end">
          @if (c.lastMessage) { <span class="muted small">{{ i18n.date(c.lastMessage.createdAt) }}</span> }
          @if (c.unread > 0) { <span class="count" [title]="'inbox.unread' | t: { n: c.unread }">{{ c.unread > 99 ? '99+' : c.unread }}</span> }
          @else { <app-status [status]="c.request.status" /> }
        </div>
      </a>
    }`,
})
export class JobChatsComponent {
  chats = input.required<ChatSummary[]>();
  i18n = inject(I18n);
}
