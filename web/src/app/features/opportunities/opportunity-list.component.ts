import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { Api } from '../../core/api.service';
import { Company, Opportunity, Page } from '../../core/api.models';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { ROLE_CATEGORIES, SENIORITIES, SkeletonComponent } from '../../shared/shared';

@Component({
  selector: 'app-opportunity-list',
  standalone: true,
  styles: [`
    .filters { display: grid; gap: .6rem; grid-template-columns: minmax(180px, 2fr) repeat(3, minmax(120px, 1fr)) minmax(110px, 1fr) auto; align-items: center; }
    .filters > * { width: 100%; min-width: 0; }
    @media (max-width: 900px) {
      .filters { grid-template-columns: 1fr 1fr; }
      .filters .q, .filters .go { grid-column: 1 / -1; }
    }
  `],
  imports: [FormsModule, RouterLink, TranslatePipe, SkeletonComponent],
  template: `
    <main class="container stack">
      <h1>{{ 'nav.opportunities' | t }}</h1>
      <form class="card filters" (ngSubmit)="search(0)" role="search">
        <input name="q" class="q" [(ngModel)]="f.q" [placeholder]="'opp.searchPlaceholder' | t" [attr.aria-label]="'opp.searchPlaceholder' | t">
        <select name="role" [(ngModel)]="f.roleCategory">
          <option value="">{{ 'opp.allRoles' | t }}</option>
          @for (r of roles; track r) { <option [value]="r">{{ 'roleCat.' + r | t }}</option> }
        </select>
        <select name="sen" [(ngModel)]="f.seniority">
          <option value="">{{ 'opp.allSeniority' | t }}</option>
          @for (s of seniorities; track s) { <option [value]="s">{{ 'seniority.' + s | t }}</option> }
        </select>
        <select name="co" [(ngModel)]="f.companyId">
          <option [ngValue]="undefined">{{ 'candidate.anyCompany' | t }}</option>
          @for (c of companies(); track c.id) { <option [ngValue]="c.id">{{ c.name }}</option> }
        </select>
        <input name="loc" [(ngModel)]="f.location" [placeholder]="'opp.location' | t" [attr.aria-label]="'opp.location' | t">
        <button type="submit" class="go">{{ 'common.search' | t }}</button>
      </form>

      @if (page(); as p) {
        @if (p.content.length === 0) { <div class="empty"><span class="icon" aria-hidden="true">🔍</span><span>{{ 'opp.noResults' | t }}</span></div> }
        <div class="grid">
          @for (o of p.content; track o.id) {
            <a class="card stack" [routerLink]="['/opportunities', o.id]">
              <div class="muted small">{{ o.companyName }}</div>
              <h3>{{ o.title }}</h3>
              <div class="row small">
                <span class="badge">{{ 'roleCat.' + o.roleCategory | t }}</span>
                @if (o.seniority) { <span class="badge" data-tone="muted">{{ 'seniority.' + o.seniority | t }}</span> }
                @if (o.location) { <span class="muted">{{ o.location }}</span> }
                @if (o.workMode) { <span class="badge" data-tone="muted">{{ 'workMode.' + o.workMode | t }}</span> }
                @if (o.internal) { <span class="badge" data-tone="info">{{ 'opp.internal' | t }}</span> }
              </div>
              <div class="muted small">{{ (o.openOffers === 1 ? 'opp.referrersOne' : 'opp.referrers') | t: { n: o.openOffers } }} · {{ i18n.date(o.createdAt, false) }}</div>
            </a>
          }
        </div>
        @if (p.totalPages > 1) {
          <div class="row">
            <button class="secondary" [disabled]="p.number === 0" (click)="search(p.number - 1)">{{ 'common.prev' | t }}</button>
            <span class="muted">{{ 'common.page' | t: { n: p.number + 1 } }} / {{ p.totalPages }}</span>
            <button class="secondary" [disabled]="p.number + 1 >= p.totalPages" (click)="search(p.number + 1)">{{ 'common.next' | t }}</button>
          </div>
        }
      } @else {
        <app-skeleton />
      }
    </main>`,
})
export class OpportunityListComponent implements OnInit {
  private api = inject(Api);
  i18n = inject(I18n);
  roles = ROLE_CATEGORIES;
  seniorities = SENIORITIES;
  page = signal<Page<Opportunity> | null>(null);
  companies = signal<Company[]>([]);
  f: { q?: string; roleCategory: string; seniority: string; companyId?: number; location?: string } = { roleCategory: '', seniority: '' };

  ngOnInit() {
    this.api.companies().subscribe(c => this.companies.set(c));
    this.search(0);
  }

  search(page: number) {
    this.api.searchOpportunities({ ...this.f, page, size: 18 }).subscribe(p => this.page.set(p));
  }
}
