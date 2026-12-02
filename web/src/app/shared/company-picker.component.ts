import { Component, DestroyRef, ElementRef, HostListener, OnInit, computed, effect, inject, input, model, signal, untracked } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormsModule } from '@angular/forms';
import { Subject, debounceTime, of, switchMap } from 'rxjs';
import { Api } from '../core/api.service';
import { Company } from '../core/api.models';
import { TranslatePipe } from '../core/i18n/i18n.service';

/** What was picked: an existing company (with id), or a new name to add. */
export interface CompanyChoice { id?: number; name: string; approved?: boolean; }

/** Lower-cased, single-spaced: the same comparison the server uses ("Nokia" = "nokia" = " NOKIA "). */
export const companyKey = (s: string) => s.trim().replace(/\s+/g, ' ').toLowerCase();

/**
 * Type a company name: matching companies appear (ignoring case), pick one, or add a new one if it isn't
 * there. New companies are checked by our team.
 */
@Component({
  selector: 'app-company-picker',
  standalone: true,
  imports: [FormsModule, TranslatePipe],
  styles: [`
    :host { display: block; position: relative; }
    input { width: 100%; }
    .list {
      position: absolute; inset-inline: 0; top: calc(100% + 4px); z-index: 20; max-height: 280px; overflow-y: auto;
      background: var(--surface); border: 1px solid var(--line); border-radius: var(--radius-sm); box-shadow: var(--shadow-lg);
      padding: .3rem; margin: 0; list-style: none;
    }
    .opt { display: flex; align-items: center; justify-content: space-between; gap: .5rem; padding: .55rem .65rem; border-radius: 6px; cursor: pointer; }
    .opt.active, .opt:hover { background: var(--surface-2); }
    .opt.add { color: var(--brand); font-weight: 600; border-top: 1px solid var(--line); margin-top: .2rem; }
    .chosen { display: flex; align-items: center; gap: .5rem; margin-top: .45rem; font-size: .85rem; }
    mark { background: none; color: var(--brand); font-weight: 700; }
  `],
  template: `
    <input type="text" [(ngModel)]="query" name="companyQuery" autocomplete="off" maxlength="120"
           [placeholder]="'company.placeholder' | t" role="combobox" aria-autocomplete="list"
           [attr.aria-expanded]="open()" [attr.aria-label]="'company.placeholder' | t"
           (ngModelChange)="typed($event)" (focus)="query.trim() && open.set(true)" (keydown)="key($event)">
    @if (open() && (results().length || showAdd())) {
      <ul class="list" role="listbox">
        @for (c of results(); track c.id; let i = $index) {
          <li class="opt" role="option" [class.active]="active() === i" [attr.aria-selected]="active() === i"
              (mousedown)="$event.preventDefault(); pick(c)">
            <span>{{ before(c.name) }}<mark>{{ match(c.name) }}</mark>{{ after(c.name) }}</span>
            @if (!c.approved) { <span class="badge" data-tone="warn">{{ 'company.awaiting' | t }}</span> }
          </li>
        }
        @if (showAdd()) {
          <li class="opt add" role="option" [class.active]="active() === results().length"
              (mousedown)="$event.preventDefault(); addNew()">
            ＋ {{ 'company.add' | t: { name: cleaned() } }}
          </li>
        }
      </ul>
    }
    @if (value(); as v) {
      <div class="chosen">
        @if (v.id) {
          <span class="badge" data-tone="good">✓ {{ v.name }}</span>
          @if (v.approved === false) { <span class="muted">{{ 'company.awaitingHint' | t }}</span> }
        } @else {
          <span class="badge" data-tone="warn">＋ {{ v.name }}</span><span class="muted">{{ 'company.newHint' | t }}</span>
        }
      </div>
    }`,
})
export class CompanyPickerComponent implements OnInit {
  value = model<CompanyChoice | null>(null);
  /** Optional starting text (e.g. the current company). */
  initial = input<string>('');

  private api = inject(Api);
  private host = inject(ElementRef<HTMLElement>);
  private destroyRef = inject(DestroyRef);
  private search$ = new Subject<string>();

  query = '';
  results = signal<Company[]>([]);
  open = signal(false);
  active = signal(-1);
  private lastQuery = signal('');
  cleaned = computed(() => this.lastQuery().trim().replace(/\s+/g, ' '));
  /** Offer "add" only when nothing with this exact name (ignoring case) exists. */
  showAdd = computed(() => this.cleaned().length >= 2 && !this.results().some(c => companyKey(c.name) === companyKey(this.cleaned())));

  constructor() {
    // a value set by name only (e.g. the current company, pre-filled): if it's a company we already have, use it,
    // so it isn't shown as "new"
    effect(() => {
      const v = this.value();
      if (!v || v.id) return;
      untracked(() => {
        if (!this.query) this.query = v.name;
        this.api.companies(v.name).subscribe(list => {
          const same = list.find(c => companyKey(c.name) === companyKey(v.name));
          if (same && companyKey(this.value()?.name ?? '') === companyKey(v.name) && !this.value()?.id) {
            this.value.set({ id: same.id, name: same.name, approved: same.approved });
          }
        });
      });
    });
  }

  ngOnInit() {
    const start = this.value()?.name || this.initial();
    if (start) this.query = start;
    this.search$.pipe(
      debounceTime(200),
      switchMap(q => (q.trim().length ? this.api.companies(q) : of([] as Company[]))),
      takeUntilDestroyed(this.destroyRef),
    ).subscribe(list => { this.results.set(list); this.active.set(list.length ? 0 : (this.showAdd() ? 0 : -1)); });
  }

  typed(q: string) {
    this.lastQuery.set(q);
    // typing again clears the previous pick, unless it still names the same company
    const v = this.value();
    if (v && companyKey(v.name) !== companyKey(q)) this.value.set(null);
    this.open.set(!!q.trim());
    this.search$.next(q);
  }

  pick(c: Company) {
    this.value.set({ id: c.id, name: c.name, approved: c.approved });
    this.query = c.name;
    this.open.set(false);
  }

  addNew() {
    this.value.set({ name: this.cleaned() });
    this.query = this.cleaned();
    this.open.set(false);
  }

  key(e: KeyboardEvent) {
    const count = this.results().length + (this.showAdd() ? 1 : 0);
    if (!this.open() || !count) return;
    if (e.key === 'ArrowDown') { e.preventDefault(); this.active.set((this.active() + 1) % count); }
    else if (e.key === 'ArrowUp') { e.preventDefault(); this.active.set((this.active() - 1 + count) % count); }
    else if (e.key === 'Enter') {
      e.preventDefault();
      const i = this.active();
      if (i >= 0 && i < this.results().length) this.pick(this.results()[i]);
      else if (this.showAdd()) this.addNew();
    } else if (e.key === 'Escape') { this.open.set(false); }
  }

  // highlight the part that matches what was typed (case-insensitive)
  private at(name: string) { return companyKey(name).indexOf(companyKey(this.lastQuery())); }
  before(name: string) { const i = this.at(name); return i < 0 ? name : name.slice(0, i); }
  match(name: string) { const i = this.at(name); return i < 0 ? '' : name.slice(i, i + companyKey(this.lastQuery()).length); }
  after(name: string) { const i = this.at(name); return i < 0 ? '' : name.slice(i + companyKey(this.lastQuery()).length); }

  @HostListener('document:click', ['$event'])
  outside(e: Event) { if (!this.host.nativeElement.contains(e.target as Node)) this.open.set(false); }
}
