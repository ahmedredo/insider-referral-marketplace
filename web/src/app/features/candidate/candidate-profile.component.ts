import { Component, OnInit, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Api } from '../../core/api.service';
import { CandidateProfile, Company, Interest, PointsBalance } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { CvLinksComponent } from './cv-links.component';
import { AvatarComponent } from '../../shared/avatar.component';
import { ROLE_CATEGORIES, SENIORITIES, Toast, SkeletonComponent } from '../../shared/shared';

@Component({
  selector: 'app-candidate-profile',
  standalone: true,
  imports: [FormsModule, TranslatePipe, SkeletonComponent, CvLinksComponent, AvatarComponent],
  template: `
    <main class="container stack">
      <h1>{{ 'candidate.profileTitle' | t }}</h1>
      @if (welcome() === '1') {
        <div class="notice good">{{ 'cv.welcome' | t }}</div>
      }

      @if (profile(); as p) {
        <div class="grid">
          <section class="card stack">
            <div class="row" style="gap:1rem;align-items:center">
              <app-avatar [fileId]="p.photoFileId" [size]="64" [fallback]="(p.fullName || '?').charAt(0).toUpperCase()" [alt]="p.fullName" />
              <label style="flex:1">{{ 'cand.photo' | t }}
                <input type="file" accept="image/png,image/jpeg,image/webp" (change)="uploadPhoto($event)">
              </label>
            </div>
            <label>{{ 'ref.realName' | t }} <input [(ngModel)]="fullName" name="fullName">
              <span class="muted small" style="font-weight:400">{{ 'cand.realNameHint' | t }}</span></label>
            <button (click)="saveName()" [disabled]="!fullName.trim()">{{ 'common.save' | t }}</button>
          </section>

          <section class="card stack">
            <h3>{{ 'candidate.points' | t }}</h3>
            @if (points(); as pt) {
              <div style="font-size:2rem;font-weight:700">{{ pt.balance }}</div>
              <p class="muted small">{{ 'candidate.pointsText' | t: { balance: pt.balance, daily: pt.dailyAllowance } }}</p>
            }
          </section>

        </div>

        <section class="card stack" id="cvs">
          <div>
            <h2>{{ 'cv.title' | t }}</h2>
            <p class="muted small" style="margin:0">{{ 'cv.intro' | t }}</p>
          </div>
          <app-cv-links />
        </section>

        <section class="card stack">
          <h2>{{ 'candidate.interests' | t }}</h2>
          <p class="muted small">{{ 'candidate.interestsText' | t }}</p>
          @for (it of interests; track $index) {
            <div class="row">
              <select [(ngModel)]="it.roleCategory" [name]="'rc' + $index">
                <option [ngValue]="null">{{ 'opp.allRoles' | t }}</option>
                @for (r of roles; track r) { <option [ngValue]="r">{{ 'roleCat.' + r | t }}</option> }
              </select>
              <select [(ngModel)]="it.companyId" [name]="'co' + $index">
                <option [ngValue]="null">{{ 'candidate.anyCompany' | t }}</option>
                @for (c of companies(); track c.id) { <option [ngValue]="c.id">{{ c.name }}</option> }
              </select>
              <select [(ngModel)]="it.seniority" [name]="'se' + $index">
                <option [ngValue]="null">{{ 'opp.allSeniority' | t }}</option>
                @for (s of seniorities; track s) { <option [ngValue]="s">{{ 'seniority.' + s | t }}</option> }
              </select>
              <button class="secondary" (click)="interests.splice($index, 1)">{{ 'candidate.remove' | t }}</button>
            </div>
          }
          <div class="row">
            <button class="secondary" (click)="addInterest()" [disabled]="interests.length >= 20">+ {{ 'candidate.addInterest' | t }}</button>
            <button (click)="saveInterests()">{{ 'common.save' | t }}</button>
          </div>
        </section>
      } @else {
        <app-skeleton />
      }
    </main>`,
})
export class CandidateProfileComponent implements OnInit {
  private api = inject(Api);
  private i18n = inject(I18n);
  private toast = inject(Toast);
  roles = ROLE_CATEGORIES;
  seniorities = SENIORITIES;
  profile = signal<CandidateProfile | null>(null);
  points = signal<PointsBalance | null>(null);
  companies = signal<Company[]>([]);
  /** ?welcome=1 right after sign-up: ask for a CV link first. */
  welcome = input<string>();
  fullName = '';
  interests: Interest[] = [];

  ngOnInit() {
    this.api.candidateProfile().subscribe(p => { this.profile.set(p); this.fullName = p.fullName; });
    this.api.points().subscribe(p => this.points.set(p));
    this.api.interests().subscribe(l => (this.interests = l.map(i => ({ roleCategory: null, companyId: null, seniority: null, ...i }))));
    this.api.companies().subscribe(c => this.companies.set(c));
  }

  saveName() {
    this.api.updateCandidateProfile({ fullName: this.fullName.trim() }).subscribe({
      next: p => { this.profile.set(p); this.toast.ok(this.i18n.t('common.saved')); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  uploadPhoto(ev: Event) {
    const input = ev.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    this.api.upload('PHOTO', file).subscribe({
      next: f => this.api.updateCandidateProfile({ photoFileId: f.id }).subscribe({
        next: p => { this.profile.set(p); this.toast.ok(this.i18n.t('ref.photoSaved')); },
        error: e => this.toast.err(this.i18n.error(e)),
      }),
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }

  addInterest() { this.interests.push({ roleCategory: null, companyId: null, seniority: null }); }

  saveInterests() {
    const list = this.interests.filter(i => i.roleCategory || i.companyId);
    this.api.replaceInterests(list).subscribe({
      next: l => { this.interests = l; this.toast.ok(this.i18n.t('common.saved')); },
      error: e => this.toast.err(this.i18n.error(e)),
    });
  }
}
