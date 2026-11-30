import { Component, OnInit, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { AdminUser, BlacklistEntry, Page, Role } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Toast, TrackRecordComponent } from '../../shared/shared';

@Component({
  selector: 'app-admin-users',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe],
  template: `
    <main class="container stack">
      <div class="row spread"><h1>{{ 'admin.usersTitle' | t }}</h1><a routerLink="/admin/blacklist">{{ 'admin.blacklistTitle' | t }} →</a></div>
      <form class="card row" (ngSubmit)="search(0)">
        <input name="q" [(ngModel)]="q" [placeholder]="'admin.searchUsers' | t" style="flex:1;min-width:200px" dir="auto">
        <select name="role" [(ngModel)]="role">
          <option value="">{{ 'admin.allRoles' | t }}</option>
          <option value="CANDIDATE">{{ 'actor.CANDIDATE' | t }}</option>
          <option value="REFERRER">{{ 'actor.REFERRER' | t }}</option>
        </select>
        <select name="status" [(ngModel)]="status">
          <option value="">{{ 'admin.allStatuses' | t }}</option>
          <option value="ACTIVE">{{ 'admin.userStatus.ACTIVE' | t }}</option>
          <option value="BLOCKED">{{ 'admin.userStatus.BLOCKED' | t }}</option>
        </select>
        <button type="submit">{{ 'common.search' | t }}</button>
      </form>
      @if (page(); as p) {
        @if (p.content.length === 0) { <p class="muted">{{ 'common.empty' | t }}</p> }
        <div class="card" style="overflow-x:auto"><table><tbody>
          @for (u of p.content; track u.id) {
            <tr>
              <td><a [routerLink]="['/admin/users', u.id]"><strong>{{ u.fullName || u.username }}</strong></a>
                <div class="small muted" dir="ltr">&#64;{{ u.username }}@if (u.email) { · {{ u.email }} }</div></td>
              <td class="small">@for (r of (u.roles ?? [u.role]); track r) { <span class="badge" data-tone="muted">{{ 'actor.' + r | t }}</span> }
                @if (u.companyName) { <div class="muted">{{ u.roleTitle }} · {{ u.companyName }}</div> }</td>
              <td><span class="badge" [attr.data-tone]="u.status === 'BLOCKED' ? 'bad' : 'good'">{{ 'admin.userStatus.' + u.status | t }}</span></td>
            </tr>
          }
        </tbody></table></div>
        @if (p.totalPages > 1) {
          <div class="row">
            <button class="secondary" [disabled]="p.number === 0" (click)="search(p.number - 1)">{{ 'common.prev' | t }}</button>
            <button class="secondary" [disabled]="p.number + 1 >= p.totalPages" (click)="search(p.number + 1)">{{ 'common.next' | t }}</button>
          </div>
        }
      }
    </main>`,
})
export class AdminUsersComponent implements OnInit {
  private api = inject(Api);
  page = signal<Page<AdminUser> | null>(null);
  q = '';
  role: Role | '' = '';
  status: 'ACTIVE' | 'BLOCKED' | '' = '';

  ngOnInit() { this.search(0); }

  search(page: number) {
    this.api.adminUsers({ q: this.q.trim() || undefined, role: this.role || undefined, status: this.status || undefined, page })
      .subscribe(p => this.page.set(p));
  }
}

@Component({
  selector: 'app-admin-user',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe, TrackRecordComponent],
  template: `
    <main class="container narrow stack">
      <a routerLink="/admin/users" class="small">← {{ 'common.back' | t }}</a>
      @if (u(); as x) {
        <section class="card stack">
          <div class="row spread">
            <h1>{{ x.fullName || x.username }}</h1>
            <span class="badge" [attr.data-tone]="x.status === 'BLOCKED' ? 'bad' : 'good'">{{ 'admin.userStatus.' + x.status | t }}</span>
          </div>
          <span class="muted">@for (r of (x.roles ?? [x.role]); track r; let last = $last) {{{ 'actor.' + r | t }}@if (!last) { + }} · {{ 'admin.since' | t: { t: i18n.date(x.createdAt, false) } }}</span>
          <div class="small" dir="ltr">&#64;{{ x.username }}@if (x.email) { · {{ x.email }} }</div>
          @if (x.linkedinUrl) { <a class="small" [href]="'https://www.' + x.linkedinUrl" target="_blank" rel="noopener" dir="ltr">{{ x.linkedinUrl }} ↗</a> }
          @if ((x.roles ?? [x.role]).includes('REFERRER')) {
            <div class="small">{{ x.roleTitle }} · {{ x.companyName }} ·
              {{ x.verificationStatus }} · {{ (x.displayMode === 'ANONYMOUS' ? 'opp.anonymous' : 'admin.public') | t }}</div>
            @if (x.referrerStats) { <app-track [stats]="x.referrerStats" /> }
          }
          @if (x.status === 'BLOCKED') {
            <div class="notice bad">{{ 'admin.blockedOn' | t: { t: i18n.date(x.blockedAt) } }} — {{ x.blockedReason }}</div>
          }
        </section>
        @if (x.role !== 'ADMIN') {
          <section class="card stack">
            @if (x.status === 'ACTIVE') {
              <h3>{{ 'admin.block' | t }}</h3>
              <p class="muted small">{{ 'admin.blockText' | t }}</p>
              <textarea [(ngModel)]="reason" name="reason" [placeholder]="'admin.blockReason' | t"></textarea>
              <div><button class="danger" (click)="block()" [disabled]="!reason.trim()">{{ 'admin.block' | t }}</button></div>
            } @else {
              <div><button (click)="unblock()">{{ 'admin.unblock' | t }}</button></div>
            }
          </section>
        }
      }
    </main>`,
})
export class AdminUserComponent implements OnInit {
  id = input.required<string>();
  private api = inject(Api);
  private toast = inject(Toast);
  i18n = inject(I18n);
  u = signal<AdminUser | null>(null);
  reason = '';

  ngOnInit() { this.api.adminUser(Number(this.id())).subscribe(x => this.u.set(x)); }

  block() {
    if (!confirm(this.i18n.t('admin.blockConfirm'))) return;
    this.api.adminBlock(Number(this.id()), this.reason.trim()).subscribe({
      next: x => { this.u.set(x); this.toast.ok('✓'); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  unblock() {
    this.api.adminUnblock(Number(this.id())).subscribe({
      next: x => { this.u.set(x); this.toast.ok('✓'); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }
}

/** Emails and LinkedIn profiles that can't register again (spec 7). Unblocking a user removes their entries. */
@Component({
  selector: 'app-admin-blacklist',
  standalone: true,
  imports: [RouterLink, TranslatePipe],
  template: `
    <main class="container stack">
      <a routerLink="/admin/users" class="small">← {{ 'common.back' | t }}</a>
      <h1>{{ 'admin.blacklistTitle' | t }}</h1>
      <p class="muted small">{{ 'admin.blacklistText' | t }}</p>
      @if (items().length === 0) { <p class="muted">{{ 'common.empty' | t }}</p> }
      <div class="card" style="overflow-x:auto"><table><tbody>
        @for (b of items(); track b.id) {
          <tr>
            <td dir="ltr" class="small">{{ b.email }}</td>
            <td dir="ltr" class="small">{{ b.linkedinUrl }}</td>
            <td class="small user-text">{{ b.reason }}</td>
            <td class="small muted">{{ i18n.date(b.createdAt) }}</td>
            <td>@if (b.userId) { <a [routerLink]="['/admin/users', b.userId]">{{ 'common.view' | t }}</a> }</td>
          </tr>
        }
      </tbody></table></div>
    </main>`,
})
export class AdminBlacklistComponent implements OnInit {
  private api = inject(Api);
  i18n = inject(I18n);
  items = signal<BlacklistEntry[]>([]);
  ngOnInit() { this.api.adminBlacklist().subscribe(l => this.items.set(l)); }
}
