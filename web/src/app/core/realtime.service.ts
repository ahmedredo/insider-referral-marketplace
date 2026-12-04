import { Injectable, NgZone, effect, inject } from '@angular/core';
import { Subject } from 'rxjs';
import { ChatMessage, ReadReceipt, TypingSignal } from './api.models';
import { AuthService } from './auth.service';

/**
 * Minimal STOMP 1.2 client over the browser WebSocket (no extra dependency).
 * Connects while logged in, subscribes to the user's chat + notification queues and reconnects
 * with backoff. After a reconnect, `reconnected$` fires so screens can fetch what they missed.
 * The server sends a heart-beat every 10s: when nothing arrives for a while the socket is dead
 * (laptop slept, Wi-Fi changed, a proxy dropped it) and we reconnect instead of silently missing messages.
 */
@Injectable({ providedIn: 'root' })
export class Realtime {
  private auth = inject(AuthService);
  private zone = inject(NgZone);

  /** New and changed (edited / deleted) chat messages. */
  readonly chat$ = new Subject<ChatMessage>();
  /** The other party read your messages up to an id. */
  readonly chatRead$ = new Subject<ReadReceipt>();
  /** The other party is typing. */
  readonly typing$ = new Subject<TypingSignal>();
  /** This user just read a chat here (badges re-count). */
  readonly readLocally$ = new Subject<number>();
  /** This user just marked notifications read here (the bell re-counts at once). */
  readonly notificationsRead$ = new Subject<void>();
  readonly notifications$ = new Subject<Record<string, unknown>>();
  readonly reconnected$ = new Subject<void>();
  /** Admins only: the admin view of every new / edited / deleted chat message (dispute pages). */
  readonly adminChat$ = new Subject<ChatMessage>();

  private ws: WebSocket | null = null;
  private retry = 0;
  private timer: ReturnType<typeof setTimeout> | null = null;
  private wanted = false;
  private everConnected = false;
  private connected = false;
  private lastSeen = 0;
  private opening = false;
  private watchdog: ReturnType<typeof setInterval> | null = null;

  constructor() {
    effect(() => {
      const loggedIn = this.auth.loggedIn();   // admins too: live notification badge
      if (loggedIn) this.start();
      else this.stop();
    });
    // back to the tab / back online: a socket that died meanwhile is replaced right away, not after the backoff
    document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') this.check(); });
    window.addEventListener('online', () => this.check());
  }

  /** Tell the other party in this chat that we're typing (best effort; nothing happens while offline). */
  sendTyping(requestId: number) {
    if (this.connected && this.ws?.readyState === WebSocket.OPEN) {
      this.ws.send(frame('SEND', { destination: `/app/chat/${requestId}/typing`, 'content-type': 'application/json' }, '{}'));
    }
  }

  /** Reconnect now if the socket is gone or silent for longer than the heart-beat allows. */
  private check() {
    if (!this.wanted || this.opening) return;
    if (this.ws && !this.connected) return;                                    // still connecting
    if (this.connected && Date.now() - this.lastSeen <= STALE_MS) return;     // alive
    this.reconnectNow();
  }

  private reconnectNow() {
    if (this.timer) clearTimeout(this.timer);
    this.timer = null;
    this.drop();
    this.open();
  }

  /** Forget the current socket without waiting for its close handshake (a dead socket may never answer). */
  private drop() {
    if (this.watchdog) clearInterval(this.watchdog);
    this.watchdog = null;
    this.connected = false;
    const ws = this.ws;
    this.ws = null;
    if (ws) {
      ws.onopen = ws.onmessage = ws.onclose = ws.onerror = null;
      try { ws.close(); } catch { /* already closed */ }
    }
  }

  private start() {
    if (this.wanted) return;
    this.wanted = true;
    this.open();
  }

  private stop() {
    this.wanted = false;
    if (this.timer) clearTimeout(this.timer);
    this.timer = null;
    this.drop();
    this.everConnected = false;
  }

  private async open() {
    if (this.opening) return;
    this.opening = true;
    let token: string | null;
    try {
      // first connect reuses the current token; reconnects get a fresh one (the old one may have expired)
      token = this.everConnected || this.retry > 0 ? await this.auth.freshToken() : await this.auth.ensureToken();
    } finally {
      this.opening = false;
    }
    if (!token || !this.wanted || this.ws) return;
    const proto = location.protocol === 'https:' ? 'wss' : 'ws';
    const ws = new WebSocket(`${proto}://${location.host}/ws`);
    this.ws = ws;

    // we ask the server for a beat every 10s (and send none: hidden tabs throttle timers)
    ws.onopen = () => ws.send(frame('CONNECT', {
      'accept-version': '1.2', host: location.hostname, 'heart-beat': '0,10000', Authorization: `Bearer ${token}`,
    }));

    ws.onmessage = ev => {
      this.lastSeen = Date.now();
      for (const raw of String(ev.data).split('\0')) {
        const f = parse(raw);
        if (!f) continue;
        if (f.command === 'CONNECTED') {
          this.retry = 0;
          ws.send(frame('SUBSCRIBE', { id: 'chat', destination: '/user/queue/chat' }));
          ws.send(frame('SUBSCRIBE', { id: 'notif', destination: '/user/queue/notifications' }));
          ws.send(frame('SUBSCRIBE', { id: 'read', destination: '/user/queue/chat-read' }));
          ws.send(frame('SUBSCRIBE', { id: 'typing', destination: '/user/queue/chat-typing' }));
          if (this.auth.holds('ADMIN')) ws.send(frame('SUBSCRIBE', { id: 'admin-chat', destination: '/topic/admin/chat' }));
          this.connected = true;
          if (this.watchdog) clearInterval(this.watchdog);
          this.watchdog = setInterval(() => this.check(), 5_000);
          if (this.everConnected) this.zone.run(() => this.reconnected$.next());
          this.everConnected = true;
        } else if (f.command === 'MESSAGE') {
          let body: unknown;
          try { body = JSON.parse(f.body); } catch { continue; }
          const sub = f.headers['subscription'];
          this.zone.run(() => {
            if (sub === 'chat') this.chat$.next(body as ChatMessage);
            else if (sub === 'notif') this.notifications$.next(body as Record<string, unknown>);
            else if (sub === 'read') this.chatRead$.next(body as ReadReceipt);
            else if (sub === 'typing') this.typing$.next(body as TypingSignal);
            else if (sub === 'admin-chat') this.adminChat$.next(body as ChatMessage);
          });
        }
      }
    };

    ws.onclose = () => {
      if (this.ws !== ws) return;
      this.drop();
      if (!this.wanted) return;
      const delay = Math.min(30_000, 1000 * 2 ** this.retry++);
      this.timer = setTimeout(() => this.open(), delay);
    };
  }
}

/** No frame (not even a heart-beat) for this long means the socket is dead: 2.5 missed beats. */
const STALE_MS = 25_000;

export function frame(command: string, headers: Record<string, string>, body = ''): string {
  return command + '\n' + Object.entries(headers).map(([k, v]) => `${k}:${v}`).join('\n') + '\n\n' + body + '\0';
}

export function parse(raw: string): { command: string; headers: Record<string, string>; body: string } | null {
  const text = raw.replace(/^\n+/, '');
  if (!text) return null;
  const split = text.indexOf('\n\n');
  const head = split >= 0 ? text.slice(0, split) : text;
  const body = split >= 0 ? text.slice(split + 2) : '';
  const [command, ...lines] = head.split('\n');
  const headers: Record<string, string> = {};
  for (const l of lines) {
    const i = l.indexOf(':');
    if (i > 0) headers[l.slice(0, i)] = l.slice(i + 1);
  }
  return { command, headers, body };
}
