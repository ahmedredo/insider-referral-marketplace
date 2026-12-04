import { Component, DestroyRef, ElementRef, OnInit, ViewChild, computed, inject, input, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormsModule } from '@angular/forms';
import { Subject, debounceTime, filter, fromEvent, interval, throttleTime } from 'rxjs';
import { Api } from '../../core/api.service';
import { ActorType, ChatMessage } from '../../core/api.models';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Realtime } from '../../core/realtime.service';
import { Toast } from '../../shared/shared';

/** Messages can be edited for this long after sending (same rule as the server). */
const EDIT_WINDOW_MS = 15 * 60 * 1000;

/**
 * Live 1:1 chat for a request (spec 6.5). Messages arrive over WebSocket; a slow poll covers gaps.
 * Shows "seen" on your messages, marks the chat read while you look at it, shows "typing…",
 * and lets you edit (15 minutes) or delete your own messages.
 */
@Component({
  selector: 'app-chat-panel',
  standalone: true,
  imports: [FormsModule, TranslatePipe],
  styles: [`
    /* a fixed-size chat window: the messages scroll inside it, never the page; the box to write in stays at the bottom */
    :host { display: block; }
    .box { height: min(600px, calc(100vh - 140px)); min-height: 380px; display: flex; flex-direction: column; gap: .5rem; padding: 0; overflow: hidden; }
    .head { padding: .9rem 1rem .6rem; border-bottom: 1px solid var(--line); }
    .head h3 { margin: 0; }
    .log { flex: 1; min-height: 0; overflow-y: auto; overscroll-behavior: contain; display: flex; flex-direction: column; gap: .5rem; padding: .75rem 1rem; scroll-behavior: smooth; }
    .log .empty-chat { margin: auto; text-align: center; color: var(--muted); font-size: .9rem; max-width: 280px; }
    .log .empty-chat .icon { font-size: 1.8rem; display: block; margin-bottom: .35rem; }
    .foot { padding: 0 1rem .9rem; display: flex; flex-direction: column; gap: .35rem; }
    .msg { max-width: 80%; padding: .55rem .8rem; border-radius: 14px; border-end-start-radius: 4px; background: var(--bubble); align-self: flex-start; }
    .msg.mine { background: var(--bubble-mine); align-self: flex-end; border-end-start-radius: 14px; border-end-end-radius: 4px; }
    .msg.platform { background: var(--bubble-platform); align-self: center; max-width: 90%; border: 1px solid var(--line); border-radius: 12px; }
    .msg.deleted { background: transparent; border: 1px dashed var(--line); color: var(--muted); font-style: italic; }
    .meta { font-size: .72rem; color: var(--muted); margin-top: .15rem; display: flex; gap: .4rem; flex-wrap: wrap; align-items: center; }
    .seen { color: var(--brand); font-weight: 700; }
    .actions button { font-size: .72rem; padding: 0; }
    .original { font-size: .75rem; color: var(--muted); border-inline-start: 2px solid var(--line); padding-inline-start: .4rem; margin-top: .25rem; }
    .typing { font-size: .8rem; color: var(--muted); min-height: 1.1rem; }
    .composer { display: flex; gap: .5rem; align-items: flex-end; }
    .composer textarea { flex: 1; min-height: 44px; }
    .edit textarea { width: 100%; min-height: 60px; }
  `],
  template: `
    <section class="card box">
      <div class="head row spread">
        <h3>{{ 'chat.title' | t }}</h3>
        <span class="muted small">{{ 'chat.maskNote' | t }}</span>
      </div>
      <div class="log" #log role="log" aria-live="polite">
        @if (messages().length === 0) { <p class="empty-chat"><span class="icon" aria-hidden="true">💬</span>{{ 'chat.empty' | t }}</p> }
        @for (m of messages(); track m.id) {
          <div class="msg" [class.mine]="m.mine" [class.platform]="m.senderRole === 'ADMIN' && !m.mine" [class.deleted]="m.deleted && !isAdmin">
            @if (m.deleted && !isAdmin) {
              <div>{{ (m.mine ? 'chat.youDeleted' : 'chat.deleted') | t }}</div>
            } @else if (editingId() === m.id) {
              <form class="edit stack" (ngSubmit)="saveEdit(m)">
                <textarea name="edit" [(ngModel)]="editText" maxlength="4000" (keydown.enter)="onEditEnter($event, m)"></textarea>
                <div class="row">
                  <button type="submit" class="small" [disabled]="busy() || !editText.trim()">{{ 'common.save' | t }}</button>
                  <button type="button" class="secondary small" (click)="editingId.set(null)">{{ 'common.cancel' | t }}</button>
                </div>
              </form>
            } @else {
              @if (m.body) { <div class="user-text" style="white-space:pre-line">{{ m.body }}</div> }
              @if (m.attachmentFileId) {
                <button class="link small" (click)="open(m.attachmentFileId)">📎 {{ 'chat.attachment' | t }}</button>
              }
              @if (isAdmin && m.deleted) { <div class="original">{{ 'chat.deletedByParty' | t }}</div> }
              @if (isAdmin && m.originalBody && m.originalBody !== m.body) {
                <div class="original user-text">{{ 'chat.original' | t }}: {{ m.originalBody }}</div>
              }
            }
            <div class="meta">
              <span>{{ (m.mine ? 'chat.you' : m.senderRole === 'ADMIN' ? 'chat.platform' : 'actor.' + m.senderRole) | t }} · {{ i18n.date(m.createdAt) }}</span>
              @if (m.editedAt && !m.deleted) { <span>({{ 'chat.edited' | t }})</span> }
              @if (m.mine && !m.deleted && !isAdmin) {
                <span [class.seen]="m.seen" [title]="(m.seen ? 'chat.seen' : 'chat.sent') | t">{{ m.seen ? '✓✓ ' + ('chat.seen' | t) : '✓' }}</span>
              }
              @if (m.mine && !m.deleted && canWrite() && editingId() !== m.id) {
                <span class="actions row" style="gap:.4rem">
                  @if (m.body && editable(m)) {
                    <button class="link" (click)="startEdit(m)">{{ 'chat.edit' | t }}</button>
                  }
                  <button class="link" (click)="remove(m)">{{ (confirmDeleteId() === m.id ? 'chat.confirmDelete' : 'chat.delete') | t }}</button>
                </span>
              }
            </div>
          </div>
        }
      </div>
      <div class="foot">
      <div class="typing" aria-live="polite">
        @if (typingRole(); as role) { {{ 'chat.typing' | t: { who: ('actor.' + role | t) } }} }
      </div>
      @if (canWrite() && waiting()) {
        <p class="muted small">🔒 {{ 'chat.waitingForReferrer' | t }}</p>
      } @else if (canWrite()) {
        <form class="composer" (ngSubmit)="send()">
          <textarea name="body" [(ngModel)]="text" maxlength="4000" [placeholder]="'chat.placeholder' | t"
                    (ngModelChange)="typed$.next()" (keydown.enter)="onEnter($event)"></textarea>
          <label class="btn secondary" style="cursor:pointer" [title]="'chat.attach' | t">
            📎<input type="file" accept="image/png,image/jpeg,image/webp,application/pdf" hidden (change)="attach($event)">
          </label>
          <button type="submit" [disabled]="busy() || !text.trim()">{{ 'chat.send' | t }}</button>
        </form>
      } @else {
        <p class="muted small">{{ 'chat.readOnly' | t }}</p>
      }
      </div>
    </section>`,
})
export class ChatPanelComponent implements OnInit {
  requestId = input.required<number>();
  canWrite = input(false);
  /** The job seeker before the referrer's first message: they can read but not write yet. */
  waitForReferrer = input(false);
  @ViewChild('log') log?: ElementRef<HTMLDivElement>;

  private api = inject(Api);
  private realtime = inject(Realtime);
  private toast = inject(Toast);
  private destroyRef = inject(DestroyRef);
  private auth = inject(AuthService);
  i18n = inject(I18n);

  readonly isAdmin = this.auth.role() === 'ADMIN';
  messages = signal<ChatMessage[]>([]);
  busy = signal(false);
  text = '';
  editText = '';
  editingId = signal<number | null>(null);
  confirmDeleteId = signal<number | null>(null);
  typingRole = signal<ActorType | null>(null);
  readonly typed$ = new Subject<void>();

  private readRequests$ = new Subject<void>();
  private typingTimer: ReturnType<typeof setTimeout> | null = null;
  private confirmTimer: ReturnType<typeof setTimeout> | null = null;
  private lastMarked = 0;

  /** Still waiting: no message from the referrer yet (one arriving live unlocks the box). */
  waiting = computed(() => this.waitForReferrer() && !this.messages().some(m => m.senderRole === 'REFERRER'));

  /** Newest message id from the other party (what "read up to here" means). */
  private lastIncomingId = computed(() => [...this.messages()].reverse().find(m => !m.mine)?.id ?? 0);

  ngOnInit() {
    const id = this.requestId();
    this.api.chat(id).subscribe(list => { this.set(list); this.markRead(); });

    this.realtime.chat$.pipe(filter(m => m.requestId === id), takeUntilDestroyed(this.destroyRef)).subscribe(m => {
      this.upsert([m]);
      if (!m.mine) {
        this.typingRole.set(null);
        // replying means they've read everything before it (the server records it the same way)
        this.messages.update(list => list.map(x => (x.mine && x.id < m.id && !x.seen ? { ...x, seen: true } : x)));
        this.markRead();
      }
    });
    // the other party read our messages
    this.realtime.chatRead$.pipe(filter(r => r.requestId === id), takeUntilDestroyed(this.destroyRef)).subscribe(r =>
      this.messages.update(list => list.map(m => (m.mine && m.id <= r.lastReadId ? { ...m, seen: true } : m))));
    // "typing…" for a few seconds after each signal
    this.realtime.typing$.pipe(filter(t => t.requestId === id), takeUntilDestroyed(this.destroyRef)).subscribe(t => {
      this.typingRole.set(t.role);
      if (this.typingTimer) clearTimeout(this.typingTimer);
      this.typingTimer = setTimeout(() => this.typingRole.set(null), 5000);
    });
    // tell the other party we're typing, at most every 3 seconds
    this.typed$.pipe(throttleTime(3000), takeUntilDestroyed(this.destroyRef)).subscribe(() => this.realtime.sendTyping(id));

    this.readRequests$.pipe(debounceTime(400), takeUntilDestroyed(this.destroyRef)).subscribe(() => this.sendRead());
    fromEvent(document, 'visibilitychange').pipe(takeUntilDestroyed(this.destroyRef)).subscribe(() => this.markRead());
    this.realtime.reconnected$.pipe(takeUntilDestroyed(this.destroyRef)).subscribe(() => this.refresh());
    interval(30_000).pipe(takeUntilDestroyed(this.destroyRef)).subscribe(() => this.refresh());
  }

  onEnter(e: Event) {
    const k = e as KeyboardEvent;
    if (!k.shiftKey) { k.preventDefault(); this.send(); }
  }

  onEditEnter(e: Event, m: ChatMessage) {
    const k = e as KeyboardEvent;
    if (!k.shiftKey) { k.preventDefault(); this.saveEdit(m); }
  }

  send() {
    const body = this.text.trim();
    if (!body) return;
    this.busy.set(true);
    this.api.sendChat(this.requestId(), body).subscribe({
      next: m => { this.text = ''; this.busy.set(false); this.upsert([m]); },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  attach(ev: Event) {
    const input = ev.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    this.busy.set(true);
    this.api.upload('CHAT_ATTACHMENT', file).subscribe({
      next: f => this.api.sendChat(this.requestId(), undefined, f.id).subscribe({
        next: m => { this.busy.set(false); this.upsert([m]); },
        error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
      }),
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  editable(m: ChatMessage) { return Date.now() - new Date(m.createdAt).getTime() < EDIT_WINDOW_MS; }

  startEdit(m: ChatMessage) {
    this.editText = m.body ?? '';
    this.editingId.set(m.id);
  }

  saveEdit(m: ChatMessage) {
    const body = this.editText.trim();
    if (!body) return;
    this.busy.set(true);
    this.api.editChat(this.requestId(), m.id, body).subscribe({
      next: x => { this.busy.set(false); this.editingId.set(null); this.upsert([x]); },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  /** First click asks "sure?", the second (within 4 s) deletes. */
  remove(m: ChatMessage) {
    if (this.confirmDeleteId() !== m.id) {
      this.confirmDeleteId.set(m.id);
      if (this.confirmTimer) clearTimeout(this.confirmTimer);
      this.confirmTimer = setTimeout(() => this.confirmDeleteId.set(null), 4000);
      return;
    }
    this.confirmDeleteId.set(null);
    this.api.deleteChat(this.requestId(), m.id).subscribe({
      next: x => this.upsert([x]),
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  open(fileId: number) {
    this.api.downloadUrl(fileId).subscribe({ next: d => window.open(d.url, '_blank', 'noopener'), error: e => this.toast.err(this.i18n.error(e)) });
  }

  /** Re-reads the whole conversation: picks up anything missed, including edits, deletes and "seen". */
  private refresh() {
    this.api.chat(this.requestId()).subscribe({
      next: list => { const grew = list.length > this.messages().length; this.messages.set(list); if (grew) this.scroll(); this.markRead(); },
      error: () => {},
    });
  }

  /** Read marks only while the page is actually visible, and never for admins. */
  private markRead() {
    if (this.isAdmin || document.visibilityState !== 'visible') return;
    if (this.lastIncomingId() > this.lastMarked) this.readRequests$.next();
  }

  private sendRead() {
    const upTo = this.lastIncomingId();
    if (!upTo || upTo <= this.lastMarked) return;
    this.lastMarked = upTo;
    this.api.markChatRead(this.requestId(), upTo).subscribe({
      next: () => this.realtime.readLocally$.next(this.requestId()),
      error: () => { this.lastMarked = 0; },
    });
  }

  private set(list: ChatMessage[]) { this.messages.set(list); this.scroll(); }

  /** Adds new messages and replaces changed ones (edits, deletes). */
  private upsert(list: ChatMessage[]) {
    if (list.length === 0) return;
    const byId = new Map(this.messages().map(m => [m.id, m]));
    let added = false;
    for (const m of list) {
      const old = byId.get(m.id);
      if (!old) added = true;
      // keep "seen" if a receipt already arrived for it
      byId.set(m.id, old && old.seen && !m.seen ? { ...m, seen: true } : m);
    }
    this.messages.set([...byId.values()].sort((a, b) => a.id - b.id));
    if (added) this.scroll();
  }

  private scroll() {
    setTimeout(() => { const el = this.log?.nativeElement; if (el) el.scrollTop = el.scrollHeight; });
  }
}
