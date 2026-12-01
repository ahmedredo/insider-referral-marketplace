import { Injectable, NgZone, effect, inject } from '@angular/core';
import { Subject } from 'rxjs';
import { ChatMessage, ReadReceipt, TypingSignal } from './api.models';
import { AuthService } from './auth.service';

/**
 * Minimal STOMP 1.2 client over the browser WebSocket (no extra dependency).
 * Connects while logged in, subscribes to the user's chat + notification queues and reconnects
 * with backoff. After a reconnect, `reconnected$` fires so screens can fetch what they missed.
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
  readonly notifications$ = new Subject<Record<string, unknown>>();
  readonly reconnected$ = new Subject<void>();

  private ws: WebSocket | null = null;
  private retry = 0;
  private timer: ReturnType<typeof setTimeout> | null = null;
  private wanted = false;
  private everConnected = false;
  private connected = false;

  constructor() {
    effect(() => {
      const loggedIn = this.auth.loggedIn() && this.auth.role() !== 'ADMIN';
      if (loggedIn) this.start();
      else this.stop();
    });
  }

  /** Tell the other party in this chat that we're typing (best effort; nothing happens while offline). */
  sendTyping(requestId: number) {
    if (this.connected && this.ws?.readyState === WebSocket.OPEN) {
      this.ws.send(frame('SEND', { destination: `/app/chat/${requestId}/typing`, 'content-type': 'application/json' }, '{}'));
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
    this.ws?.close();
    this.ws = null;
    this.everConnected = false;
  }

  private async open() {
    // first connect reuses the current token; reconnects get a fresh one (the old one may have expired)
    const token = this.everConnected || this.retry > 0 ? await this.auth.freshToken() : await this.auth.ensureToken();
    if (!token || !this.wanted) return;
    const proto = location.protocol === 'https:' ? 'wss' : 'ws';
    const ws = new WebSocket(`${proto}://${location.host}/ws`);
    this.ws = ws;

    ws.onopen = () => ws.send(frame('CONNECT', {
      'accept-version': '1.2', host: location.hostname, 'heart-beat': '0,0', Authorization: `Bearer ${token}`,
    }));

    ws.onmessage = ev => {
      for (const raw of String(ev.data).split('\0')) {
        const f = parse(raw);
        if (!f) continue;
        if (f.command === 'CONNECTED') {
          this.retry = 0;
          ws.send(frame('SUBSCRIBE', { id: 'chat', destination: '/user/queue/chat' }));
          ws.send(frame('SUBSCRIBE', { id: 'notif', destination: '/user/queue/notifications' }));
          ws.send(frame('SUBSCRIBE', { id: 'read', destination: '/user/queue/chat-read' }));
          ws.send(frame('SUBSCRIBE', { id: 'typing', destination: '/user/queue/chat-typing' }));
          this.connected = true;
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
          });
        }
      }
    };

    ws.onclose = () => {
      this.connected = false;
      if (this.ws !== ws || !this.wanted) return;
      const delay = Math.min(30_000, 1000 * 2 ** this.retry++);
      this.timer = setTimeout(() => this.open(), delay);
    };
  }
}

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
