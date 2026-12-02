import { Component, OnInit, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { DisplayMode, PayoutMode, PayoutPreview, ReferrerProfile } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { AvatarComponent } from '../../shared/avatar.component';
import { Toast, TrackRecordComponent, SkeletonComponent } from '../../shared/shared';

/**
 * The referrer's identity (real name and company as on LinkedIn, real photo), how job seekers see them
 * (public, or anonymous with a unique nickname and nickname picture) and how they get paid.
 */
@Component({
  selector: 'app-referrer-profile',
  standalone: true,
  imports: [FormsModule, RouterLink, TranslatePipe, TrackRecordComponent, SkeletonComponent, AvatarComponent],
  styles: [`
    .hint.bad { color: var(--bad); }
    .layout { display: grid; gap: 1rem; grid-template-columns: minmax(0, 1.6fr) minmax(260px, 1fr); align-items: start; }
    @media (max-width: 860px) { .layout { grid-template-columns: 1fr; } }
    .photo-row { display: flex; align-items: center; gap: 1rem; }
    .hint { font-weight: 400; color: var(--muted); font-size: .8rem; }
    .chips { display: flex; flex-wrap: wrap; gap: .4rem; }
    .chip {
      background: var(--surface-2); color: var(--text); border: 1px solid var(--line); border-radius: 999px;
      padding: .25rem .7rem; min-height: 0; font-weight: 500; font-size: .84rem;
    }
    .chip:hover:not(:disabled) { background: var(--brand-soft); border-color: var(--brand); }
    .preview { position: sticky; top: 76px; }
    .pcard { display: flex; gap: .75rem; align-items: center; }
    .readonly { padding: .6rem .75rem; border: 1px dashed var(--line-strong); border-radius: var(--radius-sm); color: var(--muted); }
  `],
  template: `
    <main class="container stack">
      <h1>{{ 'ref.profileTitle' | t }}</h1>
      @if (profile(); as p) {
        @if (p.verificationStatus !== 'VERIFIED') {
          <div class="notice warn row spread">
            <span>{{ 'ref.notVerified' | t }}</span>
            <a class="btn small" routerLink="/referrer/verification">{{ 'ref.verifyNow' | t }}</a>
          </div>
        }

        <div class="layout">
          <div class="stack">
            <!-- who you really are: checked by our team against LinkedIn -->
            <section class="card stack">
              <div>
                <h2>{{ 'ref.identity' | t }}</h2>
                <p class="muted small" style="margin:0">{{ 'ref.identityText' | t }}</p>
              </div>
              <label>{{ 'ref.realName' | t }}
                <input [(ngModel)]="fullName" name="fn" maxlength="255" required>
                <span class="hint">{{ 'ref.realNameHint' | t }}</span>
              </label>
              <div class="stack" style="gap:.35rem">
                <span style="font-weight:600;font-size:.88rem">{{ 'ref.company' | t }}</span>
                <div class="readonly">
                  @if (p.companyName) { {{ p.roleTitle }} · <strong style="color:var(--text)">{{ p.companyName }}</strong> }
                  @else { {{ 'ref.companyAfterVerify' | t }} }
                </div>
                <span class="hint">{{ 'ref.companyHint' | t }}
                  <a routerLink="/referrer/verification">{{ 'ref.changeCompany' | t }}</a></span>
              </div>
              <div class="photo-row">
                <app-avatar [fileId]="p.photoFileId" [size]="64" [fallback]="initial()" [alt]="fullName" />
                <label style="flex:1">{{ 'ref.realPhoto' | t }}
                  <input type="file" accept="image/png,image/jpeg,image/webp" (change)="upload($event, 'real')">
                  <span class="hint">{{ 'ref.realPhotoHint' | t }}</span>
                </label>
              </div>
            </section>

            <!-- how job seekers see you -->
            <section class="card stack">
              <h2>{{ 'ref.displayMode' | t }}</h2>
              <div class="stack" style="gap:.45rem" role="radiogroup">
                <label class="choice" [class.chosen]="displayMode === 'PUBLIC'">
                  <input type="radio" name="dm" value="PUBLIC" [(ngModel)]="displayMode">
                  <span><strong>{{ 'ref.public' | t }}</strong><span class="hint" style="display:block">{{ 'ref.publicText' | t }}</span></span>
                </label>
                <label class="choice" [class.chosen]="displayMode === 'ANONYMOUS'">
                  <input type="radio" name="dm" value="ANONYMOUS" [(ngModel)]="displayMode">
                  <span><strong>{{ 'ref.anonymous' | t }}</strong><span class="hint" style="display:block">{{ 'ref.anonymousText' | t }}</span></span>
                </label>
              </div>

              <label class="inline">
                <input type="checkbox" [(ngModel)]="showRoleTitle" name="srt">
                <span>{{ 'ref.showRoleTitle' | t: { role: profile()?.roleTitle || ('ref.roleUnknown' | t) } }}
                  <span class="hint" style="display:block">{{ 'ref.showRoleTitleHint' | t }}</span></span>
              </label>

              @if (displayMode === 'ANONYMOUS') {
                <label>{{ 'ref.nickname' | t }}
                  <input [(ngModel)]="nickname" name="nick" maxlength="40" [placeholder]="'ref.nicknamePlaceholder' | t">
                  <span class="hint">{{ 'ref.nicknameHint' | t }}</span>
                </label>
                <div class="stack" style="gap:.35rem">
                  <div class="row" style="gap:.5rem">
                    <span class="hint">{{ 'ref.suggestions' | t }}</span>
                    <button type="button" class="link small" (click)="suggest()">↻ {{ 'ref.moreSuggestions' | t }}</button>
                  </div>
                  <div class="chips">
                    @for (s of suggestions(); track s) { <button type="button" class="chip" (click)="nickname = s">{{ s }}</button> }
                  </div>
                </div>
                <div class="photo-row">
                  <app-avatar [fileId]="p.nickPhotoFileId" [size]="64" fallback="?" [alt]="nickname" />
                  <label style="flex:1">{{ 'ref.nickPhoto' | t }}
                    <input type="file" accept="image/png,image/jpeg,image/webp" (change)="upload($event, 'nick')">
                    <span class="hint">{{ 'ref.nickPhotoHint' | t }}</span>
                  </label>
                </div>
              }
            </section>

            <section class="card stack">
              <h2>{{ 'ref.payout' | t }}</h2>
              <div class="stack" style="gap:.45rem">
                <label class="choice" [class.chosen]="payoutMode === 'DIRECT'">
                  <input type="radio" name="pm" value="DIRECT" [(ngModel)]="payoutMode">
                  <span>{{ 'ref.payoutDirect' | t: { pct: preview()?.directCommissionPct } }}</span>
                </label>
                <label class="choice" [class.chosen]="payoutMode === 'PLATFORM'">
                  <input type="radio" name="pm" value="PLATFORM" [(ngModel)]="payoutMode">
                  <span>{{ 'ref.payoutPlatform' | t: { pct: preview()?.platformCommissionPct } }}</span>
                </label>
              </div>
              @if (preview(); as pv) {
                <p class="muted small" style="margin:0">{{ 'ref.netPreview' | t: { price: pv.price, net: payoutMode === 'DIRECT' ? pv.directNet : pv.platformNet } }}</p>
              }
              @if (payoutMode === 'DIRECT') {
                <label>{{ 'ref.instapay' | t }} <input [(ngModel)]="instapay" name="ip" dir="ltr" placeholder="01012345678"></label>
                <label>{{ 'ref.instapayName' | t }}
                  <input [ngModel]="instapayName" (ngModelChange)="instapayName = $event.toUpperCase()" name="ipn" dir="ltr"
                         placeholder="AHMED R**** J****" maxlength="64" autocomplete="off" class="mono"
                         [attr.aria-invalid]="instapayName.trim() && !nameOk() ? true : null">
                  <span class="hint" [class.bad]="instapayName.trim() && !nameOk()">{{ 'ref.instapayNameHint' | t }}</span>
                </label>
              }
            </section>

            <div class="row"><button (click)="save()" [disabled]="busy() || !fullName.trim() || (payoutMode === 'DIRECT' && !nameOk())">{{ 'common.save' | t }}</button></div>
          </div>

          <!-- live preview -->
          <aside class="stack preview">
            <section class="card stack">
              <span class="hint" style="text-transform:uppercase;letter-spacing:.05em;font-weight:600">{{ 'ref.previewTitle' | t }}</span>
              <div class="pcard">
                <app-avatar [fileId]="displayMode === 'ANONYMOUS' ? p.nickPhotoFileId : p.photoFileId" [size]="52"
                            [fallback]="displayMode === 'ANONYMOUS' ? '?' : initial()" />
                <div>
                  <strong>{{ displayMode === 'ANONYMOUS' ? (nickname.trim() || ('ref.nicknamePlaceholder' | t)) : (fullName || '—') }}</strong>
                  <div class="muted small">@if (showRoleTitle) { {{ p.roleTitle || ('ref.roleUnknown' | t) }} · }{{ p.companyName || '—' }}</div>
                </div>
              </div>
              @if (p.verificationStatus === 'VERIFIED') { <span><span class="badge verified">✓ {{ 'opp.verified' | t }}</span></span> }
              <span class="hint">{{ (displayMode === 'ANONYMOUS' ? 'ref.previewAnon' : 'ref.previewPublic') | t }}</span>
            </section>
            <section class="card stack">
              <h3>{{ 'ref.stats' | t }}</h3>
              <app-track [stats]="p.stats" />
            </section>
          </aside>
        </div>
      } @else {
        <app-skeleton />
      }
    </main>`,
})
export class ReferrerProfileComponent implements OnInit {
  private api = inject(Api);
  private i18n = inject(I18n);
  private toast = inject(Toast);
  profile = signal<ReferrerProfile | null>(null);
  preview = signal<PayoutPreview | null>(null);
  suggestions = signal<string[]>([]);
  busy = signal(false);
  fullName = '';
  nickname = '';
  displayMode: DisplayMode = 'PUBLIC';
  /** Job seekers see the job title (otherwise only the company). */
  showRoleTitle = true;
  payoutMode: PayoutMode = 'DIRECT';
  instapay = '';
  /** As InstaPay shows it: AHMED R**** J**** */
  instapayName = '';
  initial = computed(() => (this.profile()?.fullName ?? '?').trim().charAt(0).toUpperCase() || '?');

  ngOnInit() {
    this.api.referrerProfile().subscribe(p => this.apply(p));
    this.api.payoutPreview().subscribe(p => this.preview.set(p));
    this.suggest();
  }

  suggest() { this.api.nicknameSuggestions().subscribe({ next: s => this.suggestions.set(s), error: () => {} }); }

  private apply(p: ReferrerProfile) {
    this.profile.set(p);
    this.fullName = p.fullName;
    this.nickname = p.nickname ?? '';
    this.displayMode = p.displayMode;
    this.payoutMode = p.payoutMode;
    this.instapay = p.instapayNumber ?? '';
    this.instapayName = p.instapayName ?? '';
    this.showRoleTitle = p.showRoleTitle !== false;
  }

  /** Same rule as the server: first name, then each other name as one letter and stars. */
  nameOk() { return /^[A-Z]{2,30}( [A-Z]\*{1,20}){1,4}$/.test(this.instapayName.trim().replace(/\s+/g, ' ')); }

  save() {
    this.busy.set(true);
    this.api.updateReferrerProfile({
      fullName: this.fullName.trim(), displayMode: this.displayMode, payoutMode: this.payoutMode,
      nickname: this.nickname.trim(), instapayNumber: this.instapay.trim() || undefined,
      instapayName: this.instapayName.trim() || undefined, showRoleTitle: this.showRoleTitle,
    }).subscribe({
      next: p => { this.busy.set(false); this.apply(p); this.toast.ok(this.i18n.t('common.saved')); },
      error: e => { this.busy.set(false); this.toast.err(this.i18n.error(e)); },
    });
  }

  upload(ev: Event, which: 'real' | 'nick') {
    const input = ev.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    this.api.upload('PHOTO', file).subscribe({
      next: f => this.api.updateReferrerProfile(which === 'real' ? { photoFileId: f.id } : { nickPhotoFileId: f.id }).subscribe({
        next: p => { this.profile.set(p); this.toast.ok(this.i18n.t('ref.photoSaved')); },
        error: e => this.toast.err(this.i18n.error(e)),
      }),
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }
}
