import { HttpErrorResponse } from '@angular/common/http';
import { Component, OnInit, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { EmploymentType, PayoutPreview, ReferrerProfile, WorkMode } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { Profession, TaxonomyService } from '../../core/taxonomy.service';
import { ProfessionPickerComponent } from '../../shared/profession-picker.component';
import { SkillsInputComponent } from '../../shared/skills-input.component';
import { CapacityMode, CapacityModeComponent } from '../../shared/capacity-mode.component';
import { Toast } from '../../shared/shared';

@Component({
  selector: 'app-post-opportunity',
  standalone: true,
  imports: [ReactiveFormsModule, RouterLink, TranslatePipe, ProfessionPickerComponent, SkillsInputComponent, CapacityModeComponent],
  template: `
    <main class="container narrow stack">
      <h1>{{ 'post.title' | t }}</h1>
      @if (profile() && profile()!.verificationStatus !== 'VERIFIED') {
        <div class="notice warn row spread">
          <span>{{ 'ref.notVerified' | t }}</span>
          <a class="btn" routerLink="/referrer/verification">{{ 'ref.verifyNow' | t }}</a>
        </div>
      }
      @if (existingId()) {
        <div class="notice warn row spread">
          <span>{{ 'post.exists' | t }}</span>
          <a class="btn" [routerLink]="['/opportunities', existingId()]">{{ 'post.join' | t }}</a>
        </div>
      }
      <form class="card stack" [formGroup]="form" (ngSubmit)="submit()">
        @if (profile()?.companyName) { <div class="muted">{{ profile()!.companyName }}</div> }
        <label>{{ 'post.jobTitle' | t }} <input formControlName="title"></label>
        <label class="inline"><input type="checkbox" formControlName="internal" (change)="syncLinkRule()"> {{ 'post.internal' | t }}</label>
        <span class="muted small">{{ 'post.internalHint' | t }}</span>
        <div class="row">
          <label style="flex:2">{{ 'post.jobLink' | t }}
            @if (form.controls.internal.value) { <span class="muted small">({{ 'common.optional' | t }})</span> }
            <input formControlName="jobLink" type="url" dir="ltr" placeholder="https://"></label>
          <label style="flex:1">{{ 'post.jobId' | t }} <input formControlName="jobExternalId" dir="ltr"></label>
        </div>
        <span class="muted small">{{ 'post.dedupHint' | t }}</span>
        <div class="row">
          <div class="stack" style="flex:2;gap:.35rem;min-width:240px">
            <span class="field-label">{{ 'tx.profession' | t }}</span>
            <app-profession-picker [value]="profession()" (valueChange)="profession.set($event)" [allowField]="false"
                                   placeholder="tx.professionPlaceholder" />
            <span class="hint">{{ 'tx.professionHint' | t }}</span>
          </div>
          <label style="flex:1;min-width:200px">{{ 'tx.industry' | t }}
            <select formControlName="industry">
              <option value="">{{ 'tx.chooseIndustry' | t }}</option>
              @for (i of tx.industries(); track i.code) { <option [value]="i.code">{{ i.name }}</option> }
            </select>
          </label>
        </div>
        <div class="stack" style="gap:.35rem">
          <span class="field-label">{{ 'tx.skills' | t }} <span class="muted small">({{ 'common.optional' | t }})</span></span>
          <app-skills-input [value]="skills()" (valueChange)="skills.set($event)" [specialization]="profession()?.specialization" />
          <span class="hint">{{ 'tx.skillsHint' | t }}</span>
        </div>
        <div class="row">
          <label>{{ 'post.seniority' | t }}
            <select formControlName="seniority">
              <option value="">—</option>
              @for (s of tx.seniorities(); track s) { <option [value]="s">{{ 'seniority.' + s | t }}</option> }
            </select>
          </label>
          <label>{{ 'opp.location' | t }} <input formControlName="location"></label>
        </div>
        <div class="row">
          <label>{{ 'post.employmentType' | t }}
            <select formControlName="employmentType">
              <option value="">—</option>
              @for (e of employmentTypes; track e) { <option [value]="e">{{ 'employment.' + e | t }}</option> }
            </select>
          </label>
          <label>{{ 'post.workMode' | t }}
            <select formControlName="workMode">
              <option value="">—</option>
              @for (w of workModes; track w) { <option [value]="w">{{ 'workMode.' + w | t }}</option> }
            </select>
          </label>
          <label>{{ 'post.deadline' | t }} <span class="muted small">({{ 'common.optional' | t }})</span>
            <input type="date" formControlName="applicationDeadline" [min]="today" dir="ltr"></label>
        </div>
        <label>{{ 'post.description' | t }} <textarea formControlName="description"></textarea></label>
        <div class="row">
          <label>{{ 'post.price' | t }} <input type="number" min="1" formControlName="price" (input)="loadPreview()"></label>
          <label>{{ 'post.capacity' | t }} <input type="number" min="1" max="500" formControlName="capacity"></label>
        </div>
        <app-capacity-mode [value]="form.controls.capacityMode.value" (valueChange)="form.controls.capacityMode.setValue($event)"
                           [capacity]="form.controls.capacity.value" />
        @if (preview(); as pv) {
          <p class="muted small">{{ 'post.net' | t: { direct: pv.directNet, platform: pv.platformNet } }}</p>
        }
        <button type="submit" [disabled]="busy()">{{ 'common.submit' | t }}</button>
      </form>
    </main>`,
})
export class PostOpportunityComponent implements OnInit {
  private api = inject(Api);
  private router = inject(Router);
  private i18n = inject(I18n);
  private toast = inject(Toast);
  tx = inject(TaxonomyService);
  profession = signal<Profession | null>(null);
  skills = signal<string[]>([]);
  employmentTypes: EmploymentType[] = ['FULL_TIME', 'PART_TIME', 'CONTRACT', 'INTERNSHIP'];
  workModes: WorkMode[] = ['ONSITE', 'HYBRID', 'REMOTE'];
  /** yyyy-mm-dd, for the date picker's minimum. */
  today = new Date().toLocaleDateString('en-CA', { timeZone: 'Africa/Cairo' });
  profile = signal<ReferrerProfile | null>(null);
  preview = signal<PayoutPreview | null>(null);
  existingId = signal<number | null>(null);
  busy = signal(false);
  form = inject(FormBuilder).nonNullable.group({
    title: ['', Validators.required],
    internal: [false],
    jobLink: ['', [Validators.required, Validators.pattern(/^https?:\/\/.+/)]],
    jobExternalId: [''],
    industry: ['', Validators.required],
    seniority: [''],
    location: [''],
    description: [''],
    employmentType: ['' as EmploymentType | ''],
    workMode: ['' as WorkMode | ''],
    applicationDeadline: [''],
    price: [200, [Validators.min(1)]],
    capacity: [10, [Validators.required, Validators.min(1), Validators.max(500)]],
    capacityMode: ['TOTAL' as CapacityMode],
  });

  ngOnInit() {
    this.tx.load();
    this.api.referrerProfile().subscribe(p => {
      this.profile.set(p);
      // the company's usual industry, set by an admin or by earlier posts
      if (p.companyId) this.api.company(p.companyId).subscribe(c => {
        if (c.industry && !this.form.controls.industry.value) this.form.controls.industry.setValue(c.industry.code);
      });
    });
    this.loadPreview();
  }

  /** A public role needs the link to the job post; an internal one doesn't. */
  syncLinkRule() {
    const link = this.form.controls.jobLink;
    link.setValidators(this.form.controls.internal.value
      ? [Validators.pattern(/^https?:\/\/.+/)]
      : [Validators.required, Validators.pattern(/^https?:\/\/.+/)]);
    link.updateValueAndValidity();
  }

  loadPreview() {
    const price = this.form.controls.price.value;
    this.api.payoutPreview(price > 0 ? price : undefined).subscribe(p => this.preview.set(p));
  }

  submit() {
    if (this.form.invalid || !this.profession()?.specialization) {
      this.form.markAllAsTouched();
      this.toast.err(this.i18n.t(!this.profession()?.specialization ? 'tx.professionRequired' : 'common.fixForm'));
      return;
    }
    this.busy.set(true);
    this.existingId.set(null);
    const v = this.form.getRawValue();
    this.api.createOpportunity({
      title: v.title, specialization: this.profession()!.specialization!, industry: v.industry || undefined, skills: this.skills(),
      capacity: v.capacity, capacityMode: v.capacityMode, price: v.price || undefined,
      jobLink: v.jobLink || undefined, jobExternalId: v.jobExternalId || undefined, seniority: v.seniority || undefined,
      location: v.location || undefined, description: v.description || undefined,
      internal: v.internal, employmentType: v.employmentType || undefined, workMode: v.workMode || undefined,
      applicationDeadline: v.applicationDeadline || undefined,
    }).subscribe({
      next: o => { this.toast.ok(this.i18n.t('post.created')); this.router.navigate(['/opportunities', o.id]); },
      error: (e: HttpErrorResponse) => {
        this.busy.set(false);
        if (e.error?.code === 'OPPORTUNITY_EXISTS') {
          const m = /id=(\d+)/.exec(e.error.message ?? '');
          this.existingId.set(m ? Number(m[1]) : null);
        }
        this.toast.err(this.i18n.error(e));
      },
    });
  }
}
