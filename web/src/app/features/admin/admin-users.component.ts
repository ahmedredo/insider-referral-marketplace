import { Component, ElementRef, OnInit, ViewChild, computed, inject, input, output, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { AccountRejectReason, AdminUser, Approval, BlacklistEntry, Page, Role } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { AvatarComponent } from '../../shared/avatar.component';
import { Toast, TrackRecordComponent, SkeletonComponent } from '../../shared/shared';

const REJECT_REASONS: AccountRejectReason[] = ['NAME_MISMATCH', 'COMPANY_MISMATCH', 'PHOTO_MISMATCH', 'LINKEDIN_INVALID',
  'NICKNAME_INAPPROPRIATE', 'NICK_PHOTO_INAPPROPRIATE', 'FAKE_ACCOUNT', 'OTHER'];

/** Approve / not-approve buttons with the reason window, shared by the list and the detail page. */
@Component({
  selector: 'app-review-actions',
  standalone: true,
  imports: [FormsModule, TranslatePipe],
  template: `
    <div class="row" style="gap:.5rem">
      @if (user().approvalStatus !== 'APPROVED') {
        <button class="small" (click)="approve()" [disabled]="busy()">✓ {{ 'review.approve' | t }}</button>
      }
      @if (user().approvalStatus !== 'REJECTED') {
        <button class="small secondary" style="color:var(--bad)" (click)="openReject()" [disabled]="busy()">✕ {{ 'review.reject' | t }}</button>
      }
    </div>
    <dialog #dlg>
      <form class="stack" (ngSubmit)="reject()">
        <div>
          <h2>{{ 'review.rejectTitle' | t }}</h2>
          <p class="muted small" style="margin:0">{{ 'review.rejectIntro' | t: { name: user().fullName || user().username } }}</p>
        </div>
        <div class="stack" style="gap:.4rem" role="radiogroup">
          @for (r of reasons; track r) {
            <label class="choice" [class.chosen]="reason === r">
              <input type="radio" name="rr" [value]="r" [(ngModel)]="reason">
              <span>{{ 'rejectReason.' + r | t }}</span>
            </label>
          }
        </div>
        <label>{{ 'review.note' | t }}
          @if (reason !== 'OTHER') { <span class="muted small" style="font-weight:400">({{ 'common.optional' | t }})</span> }
          <textarea name="note" [(ngModel)]="note" maxlength="2000" rows="3" [placeholder]="'review.notePlaceholder' | t"></textarea>
        </label>
        <div class="row">
          <button type="submit" class="danger" [disabled]="busy() || (reason === 'OTHER' && !note.trim())">{{ 'review.rejectSend' | t }}</button>
          <button type="button" class="secondary" (click)="dlg.close()">{{ 'common.cancel' | t }}</button>
        </div>
      </form>
    </dialog>`,
})
export class ReviewActionsComponent {
  user = input.required<AdminUser>();
  changed = output<AdminUser>();
  @ViewChild('dlg') dlg!: ElementRef<HTMLDialogElement>;
  private api = inject(Api);
  private toast = inject(Toast);
  private i18n = inject(I18n);
  reasons = REJECT_REASONS;
  reason: AccountRejectReason = 'NAME_MISMATCH';
  note = '';
  busy = signal(false);

  approve() {
    this.busy.set(true);
    this.api.adminApproveUser(this.user().id).subscribe({
      next: u => { this.busy.set(false); this.changed.emit(u); this.toast.ok(this.i18n.t('review.approved')); },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  openReject() { this.reason = 'NAME_MISMATCH'; this.note = ''; this.dlg.nativeElement.showModal(); }

  reject() {
    this.busy.set(true);
    this.api.adminRejectUser(this.user().id, this.reason, this.note.trim() || undefined).subscribe({
      next: u => { this.busy.set(false); this.dlg.nativeElement.close(); this.changed.emit(u); this.toast.ok(this.i18n.t('review.rejected')); },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }
}

type Kind = '' | 'CANDIDATE' | 'REFERRER' | 'BOTH';

@Component({
  selector: 'app-admin-users',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe, AvatarComponent, ReviewActionsComponent, SkeletonComponent],
  styles: [`
    .tabs { display: flex; gap: .25rem; flex-wrap: wrap; }
    .tabs button { background: transparent; color: var(--muted); border: 1px solid transparent; min-height: 34px; padding: .3rem .8rem; font-weight: 600; }
    .tabs button.on { background: var(--brand-soft); color: var(--brand-soft-ink); }
    .tabs button:hover:not(.on) { background: var(--surface-2); color: var(--text); }
    .filters { display: grid; gap: .6rem; grid-template-columns: 1fr auto auto; align-items: center; }
    @media (max-width: 720px) { .filters { grid-template-columns: 1fr; } }
    .person { display: grid; grid-template-columns: auto 1fr auto; gap: 1rem; align-items: center; }
    @media (max-width: 720px) { .person { grid-template-columns: auto 1fr; } .person .side { grid-column: 1 / -1; } }
    .pics { display: flex; align-items: center; }
    .pics app-avatar + app-avatar { margin-inline-start: -10px; }
    .who { min-width: 0; display: flex; flex-direction: column; gap: .2rem; }
    .who .line { display: flex; gap: .4rem; flex-wrap: wrap; align-items: center; }
    .side { display: flex; flex-direction: column; align-items: flex-end; gap: .5rem; }
    .linkedin { font-size: .82rem; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; max-width: 320px; }
  `],
  template: `
    <main class="container stack">
      <div class="page-head">
        <div><h1>{{ 'admin.usersTitle' | t }}</h1><p class="muted small">{{ 'review.intro' | t }}</p></div>
        <a routerLink="/admin/blacklist" class="small">{{ 'admin.blacklistTitle' | t }} →</a>
      </div>

      <div class="tabs" role="tablist">
        @for (k of kinds; track k.value) {
          <button role="tab" [class.on]="kind() === k.value" [attr.aria-selected]="kind() === k.value" (click)="setKind(k.value)">{{ k.label | t }}</button>
        }
      </div>

      <form class="card filters" (ngSubmit)="search(0)">
        <input name="q" [(ngModel)]="q" [placeholder]="'review.searchPlaceholder' | t" [attr.aria-label]="'review.searchPlaceholder' | t">
        <select name="approval" [(ngModel)]="approval" (ngModelChange)="search(0)" [attr.aria-label]="'review.status' | t">
          <option value="">{{ 'review.anyStatus' | t }}</option>
          <option value="PENDING">{{ 'approval.PENDING' | t }}</option>
          <option value="APPROVED">{{ 'approval.APPROVED' | t }}</option>
          <option value="REJECTED">{{ 'approval.REJECTED' | t }}</option>
        </select>
        <button type="submit">{{ 'common.search' | t }}</button>
      </form>

      @if (page(); as p) {
        @if (p.content.length === 0) { <div class="empty"><span class="icon" aria-hidden="true">📭</span><span>{{ 'common.empty' | t }}</span></div> }
        <div class="stack">
          @for (u of p.content; track u.id) {
            <article class="card person">
              <div class="pics">
                @if (u.candidatePhotoFileId || !u.referrerPhotoFileId) {
                  <app-avatar [fileId]="u.candidatePhotoFileId" [size]="52" [fallback]="initial(u)" [alt]="u.candidateName ?? ''" />
                }
                @if (u.referrerPhotoFileId) { <app-avatar [fileId]="u.referrerPhotoFileId" [size]="52" [fallback]="initial(u)" [alt]="u.referrerName ?? ''" /> }
                @if (u.nickPhotoFileId) { <app-avatar [fileId]="u.nickPhotoFileId" [size]="36" fallback="?" [alt]="u.nickname ?? ''" /> }
              </div>
              <div class="who">
                <div class="line">
                  <a [routerLink]="['/admin/users', u.id]"><strong>{{ u.fullName || u.username }}</strong></a>
                  @if (u.candidateName && u.referrerName && u.candidateName !== u.referrerName) { <span class="muted small">/ {{ u.candidateName }}</span> }
                  @if (u.nickname) { <span class="badge" data-tone="muted">🎭 {{ u.nickname }}</span> }
                </div>
                <div class="line small">
                  @for (r of (u.roles ?? [u.role]); track r) { <span class="badge" data-tone="muted">{{ 'mode.' + r | t }}</span> }
                  @if (u.companyName) { <span class="muted">{{ u.roleTitle }} · <strong style="color:var(--text)">{{ u.companyName }}</strong></span> }
                </div>
                <div class="line small muted"><span dir="ltr">&#64;{{ u.username }}@if (u.email) { · {{ u.email }} }</span></div>
                @if (u.linkedinUrl) {
                  <a class="linkedin" [href]="'https://www.' + u.linkedinUrl" target="_blank" rel="noopener noreferrer" dir="ltr">in/ {{ linkedinSlug(u.linkedinUrl) }} ↗</a>
                }
              </div>
              <div class="side">
                <div class="row" style="gap:.35rem;justify-content:flex-end">
                  <span class="badge" [attr.data-tone]="tone(u.approvalStatus)">{{ 'approval.' + u.approvalStatus | t }}</span>
                  @if (u.status === 'BLOCKED') { <span class="badge" data-tone="bad">{{ 'admin.userStatus.BLOCKED' | t }}</span> }
                </div>
                @if (u.approvalStatus === 'REJECTED' && u.approvalReason) {
                  <span class="muted small">{{ 'rejectReason.' + u.approvalReason | t }}</span>
                }
                @if (u.role !== 'ADMIN') { <app-review-actions [user]="u" (changed)="replace($event)" /> }
              </div>
            </article>
          }
        </div>
        @if (p.totalPages > 1) {
          <div class="row">
            <button class="secondary" [disabled]="p.number === 0" (click)="search(p.number - 1)">{{ 'common.prev' | t }}</button>
            <span class="muted small">{{ p.number + 1 }} / {{ p.totalPages }}</span>
            <button class="secondary" [disabled]="p.number + 1 >= p.totalPages" (click)="search(p.number + 1)">{{ 'common.next' | t }}</button>
          </div>
        }
      } @else {
        <app-skeleton />
      }
    </main>`,
})
export class AdminUsersComponent implements OnInit {
  private api = inject(Api);
  page = signal<Page<AdminUser> | null>(null);
  kind = signal<Kind>('');
  q = '';
  approval: Approval | '' = '';
  kinds: { value: Kind; label: string }[] = [
    { value: '', label: 'review.all' }, { value: 'CANDIDATE', label: 'review.candidates' },
    { value: 'REFERRER', label: 'review.referrers' }, { value: 'BOTH', label: 'review.both' },
  ];

  private route = inject(ActivatedRoute);

  ngOnInit() {
    // the dashboard opens "accounts waiting for review" as /admin/users?approval=PENDING
    const a = this.route.snapshot.queryParamMap.get('approval');
    if (a === 'PENDING' || a === 'APPROVED' || a === 'REJECTED') this.approval = a;
    this.search(0);
  }

  setKind(k: Kind) { this.kind.set(k); this.search(0); }

  search(page: number) {
    const k = this.kind();
    this.api.adminUsers({
      q: this.q.trim() || undefined, page,
      role: k === 'CANDIDATE' || k === 'REFERRER' ? k as Role : undefined,
      both: k === 'BOTH' || undefined,
      approval: this.approval || undefined,
    }).subscribe(p => this.page.set(p));
  }

  replace(u: AdminUser) {
    this.page.update(p => (p ? { ...p, content: p.content.map(x => (x.id === u.id ? u : x)) } : p));
  }

  initial(u: AdminUser) { return (u.fullName || u.username || '?').trim().charAt(0).toUpperCase(); }
  tone(a: Approval) { return a === 'APPROVED' ? 'good' : a === 'REJECTED' ? 'bad' : 'warn'; }
  linkedinSlug(url: string) { return url.replace(/^.*linkedin\.com\/in\//, '').replace(/\/$/, ''); }
}

@Component({
  selector: 'app-admin-user',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe, TrackRecordComponent, AvatarComponent, ReviewActionsComponent, SkeletonComponent],
  styles: [`
    .pics { display: flex; gap: 1rem; flex-wrap: wrap; }
    .pics figure { margin: 0; display: flex; flex-direction: column; align-items: center; gap: .35rem; font-size: .78rem; color: var(--muted); }
    dl { display: grid; grid-template-columns: max-content 1fr; gap: .45rem 1rem; margin: 0; }
    dt { color: var(--muted); font-size: .85rem; }
    dd { margin: 0; }
  `],
  template: `
    <main class="container narrow stack" style="max-width:720px">
      <a routerLink="/admin/users" class="small">← {{ 'common.back' | t }}</a>
      @if (u(); as x) {
        <section class="card stack">
          <div class="row spread">
            <h1 style="margin:0">{{ x.fullName || x.username }}</h1>
            <div class="row" style="gap:.35rem">
              <span class="badge" [attr.data-tone]="x.approvalStatus === 'APPROVED' ? 'good' : x.approvalStatus === 'REJECTED' ? 'bad' : 'warn'">{{ 'approval.' + x.approvalStatus | t }}</span>
              <span class="badge" [attr.data-tone]="x.status === 'BLOCKED' ? 'bad' : 'good'">{{ 'admin.userStatus.' + x.status | t }}</span>
            </div>
          </div>
          <div class="pics">
            @if ((x.roles ?? []).includes('CANDIDATE')) {
              <figure><app-avatar [fileId]="x.candidatePhotoFileId" [size]="96" [fallback]="(x.candidateName ?? '?').charAt(0)" />{{ 'review.candidatePhoto' | t }}</figure>
            }
            @if ((x.roles ?? []).includes('REFERRER')) {
              <figure><app-avatar [fileId]="x.referrerPhotoFileId" [size]="96" [fallback]="(x.referrerName ?? '?').charAt(0)" />{{ 'review.referrerPhoto' | t }}</figure>
              <figure><app-avatar [fileId]="x.nickPhotoFileId" [size]="96" fallback="?" />{{ 'review.nickPhoto' | t }}</figure>
            }
          </div>
          <dl>
            @if (x.candidateName) { <dt>{{ 'review.candidateName' | t }}</dt><dd>{{ x.candidateName }}</dd> }
            @if (x.referrerName) { <dt>{{ 'review.referrerName' | t }}</dt><dd>{{ x.referrerName }}</dd> }
            @if (x.nickname) { <dt>{{ 'ref.nickname' | t }}</dt><dd>🎭 {{ x.nickname }}</dd> }
            @if (x.companyName) { <dt>{{ 'ref.company' | t }}</dt><dd>{{ x.roleTitle }} · {{ x.companyName }} <span class="muted small">({{ x.verificationStatus }})</span></dd> }
            <dt>LinkedIn</dt><dd>@if (x.linkedinUrl) { <a [href]="'https://www.' + x.linkedinUrl" target="_blank" rel="noopener noreferrer" dir="ltr">{{ x.linkedinUrl }} ↗</a> }
              <span class="muted small">({{ 'setup.li.' + (x.linkedinStatus ?? 'NOT_ADDED') | t }})</span></dd>
            <dt>{{ 'auth.username' | t }}</dt><dd dir="ltr">&#64;{{ x.username }}</dd>
            @if (x.email) { <dt>{{ 'auth.email' | t }}</dt><dd><span dir="ltr">{{ x.email }}</span>
              <span class="muted small">({{ (x.emailVerified ? 'setup.email.VERIFIED' : 'setup.email.UNVERIFIED') | t }})</span></dd> }
            <dt>{{ 'review.roles' | t }}</dt><dd>@for (r of (x.roles ?? [x.role]); track r; let last = $last) {{{ 'mode.' + r | t }}@if (!last) { + }}</dd>
            <dt>{{ 'review.joined' | t }}</dt><dd>{{ i18n.date(x.createdAt, false) }}</dd>
            @if (x.displayMode) { <dt>{{ 'ref.displayMode' | t }}</dt><dd>{{ (x.displayMode === 'ANONYMOUS' ? 'ref.anonymous' : 'ref.public') | t }}</dd> }
          </dl>
          @if (x.approvalStatus === 'REJECTED') {
            <div class="notice bad">{{ 'rejectReason.' + x.approvalReason | t }}@if (x.approvalNote) { — “{{ x.approvalNote }}” }</div>
          }
          @if (x.referrerStats) { <app-track [stats]="x.referrerStats" /> }
          @if (x.role !== 'ADMIN') {
            <div><app-review-actions [user]="x" (changed)="u.set($event)" /></div>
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
      } @else {
        <app-skeleton />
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
      @if (items().length === 0) { <div class="empty"><span class="icon" aria-hidden="true">📭</span><span>{{ 'common.empty' | t }}</span></div> }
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
