import { HttpClient } from '@angular/common/http';
import { Component, DestroyRef, ElementRef, HostListener, effect, inject, input, model, signal, untracked } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormsModule } from '@angular/forms';
import { Subject, debounceTime, of, switchMap } from 'rxjs';
import { TranslatePipe } from '../core/i18n/i18n.service';

/** A skill from the shared list; matchedAlias: the spelling that was typed, when it isn't the name ("k8s"). */
export interface SkillSuggestion { name: string; type: 'SKILL' | 'TOOL' | 'CERTIFICATION'; status?: string; matchedAlias?: string; }
interface SkillCheck { match?: SkillSuggestion; didYouMean: SkillSuggestion[]; looksLikeTitle: boolean; titleHint?: SkillSuggestion; }
/** What to ask about text that wasn't picked from the list. */
interface Pending { text: string; check: SkillCheck; }

/**
 * Skills as chips, from one shared list:
 * - suggestions match any spelling ("springboot", "k8s") and show the skill's real name;
 * - with a specialization, its typical skills are offered as one-click chips;
 * - text that wasn't picked is checked first: the same skill under another spelling is used as is; a close spelling
 *   gets "did you mean"; a job title ("Java Developer") points to its skill; anything else is added as a new skill,
 *   which our team reviews.
 */
@Component({
  selector: 'app-skills-input',
  standalone: true,
  imports: [FormsModule, TranslatePipe],
  styles: [`
    :host { display: block; }
    .anchor { position: relative; }
    .box { display: flex; flex-wrap: wrap; gap: .35rem; align-items: center; padding: .35rem .45rem; min-height: 42px;
      border: 1px solid var(--line); border-radius: var(--radius-sm); background: var(--surface); }
    .box:focus-within { border-color: var(--brand); box-shadow: var(--focus); }
    .chip { display: inline-flex; align-items: center; gap: .25rem; background: var(--brand-soft); color: var(--brand-soft-ink);
      border-radius: 999px; padding: .15rem .3rem .15rem .6rem; font-size: .85rem; font-weight: 600; }
    .chip.fresh { background: var(--surface-2); color: var(--text); border: 1px dashed var(--line); }
    .chip button { min-height: 0; height: 20px; width: 20px; padding: 0; border-radius: 50%; background: transparent; color: inherit; border: 0; }
    .box input { border: 0; box-shadow: none; flex: 1; min-width: 140px; padding: .25rem; min-height: 0; background: transparent; }
    .box input:focus { box-shadow: none; }
    .list { position: absolute; inset-inline: 0; top: calc(100% + 4px); z-index: 30; background: var(--surface); border: 1px solid var(--line);
      border-radius: var(--radius-sm); box-shadow: var(--shadow-lg); padding: .3rem; margin: 0; list-style: none; max-height: 300px; overflow-y: auto; }
    .list li { padding: .45rem .6rem; border-radius: 6px; cursor: pointer; display: flex; justify-content: space-between; gap: .6rem; }
    .list li.active, .list li:hover { background: var(--surface-2); }
    .list small { color: var(--muted); }
    .ask { margin-top: .45rem; padding: .55rem .7rem; border: 1px solid var(--line); border-radius: var(--radius-sm); background: var(--surface-2);
      display: flex; flex-wrap: wrap; gap: .4rem; align-items: center; font-size: .88rem; }
    .pick { min-height: 0; padding: .2rem .65rem; border-radius: 999px; font-size: .82rem; }
    .typical { display: flex; flex-wrap: wrap; gap: .35rem; align-items: center; margin-top: .45rem; font-size: .82rem; }
    .typical button { min-height: 0; padding: .15rem .55rem; border-radius: 999px; font-size: .8rem; background: transparent;
      color: var(--brand); border: 1px solid var(--line); font-weight: 600; }
    .typical button:hover { border-color: var(--brand); }
  `],
  template: `
    <div class="anchor">
    <div class="box" (click)="focus()">
      @for (s of value(); track s) {
        <span class="chip" [class.fresh]="fresh().includes(s)" [title]="fresh().includes(s) ? ('skills.newTip' | t) : ''">
          {{ s }}@if (fresh().includes(s)) { <small>· {{ 'skills.new' | t }}</small> }
          <button type="button" (click)="remove(s); $event.stopPropagation()" [attr.aria-label]="'common.remove' | t">✕</button>
        </span>
      }
      @if (value().length < max()) {
        <input type="text" [(ngModel)]="text" name="skill" autocomplete="off" maxlength="40" role="combobox" aria-autocomplete="list"
               [attr.aria-expanded]="suggestions().length > 0"
               [placeholder]="(value().length ? 'tx.addSkill' : 'tx.skillsPlaceholder') | t" [attr.aria-label]="'tx.skills' | t"
               (ngModelChange)="typed($event)" (keydown)="key($event)">
      }
    </div>
    @if (suggestions().length) {
      <ul class="list" role="listbox">
        @for (s of suggestions(); track s.name; let i = $index) {
          <li role="option" [class.active]="active() === i" [attr.aria-selected]="active() === i"
              [attr.aria-label]="s.name" (mousedown)="$event.preventDefault(); add(s.name)">
            <span>{{ s.name }}@if (s.matchedAlias) { <small> ({{ s.matchedAlias }})</small> }</span>
            @if (s.type !== 'SKILL') { <small>{{ 'skills.type.' + s.type | t }}</small> }
          </li>
        }
      </ul>
    }
    </div>
    @if (asking(); as a) {
      <div class="ask" role="alert">
        @if (a.check.looksLikeTitle) {
          <span>{{ 'skills.looksLikeTitle' | t: { text: a.text } }}</span>
          @if (a.check.titleHint) { <button type="button" class="pick" (click)="add(a.check.titleHint.name)">＋ {{ a.check.titleHint.name }}</button> }
        } @else {
          <span>{{ 'skills.didYouMean' | t }}</span>
          @for (s of a.check.didYouMean; track s.name) {
            <button type="button" class="pick" (click)="add(s.name)">{{ s.name }}</button>
          }
          <span class="muted">{{ 'skills.or' | t }}</span>
          <button type="button" class="pick secondary" (click)="addNew(a.text)">{{ 'skills.addAsNew' | t: { text: a.text } }}</button>
        }
        <button type="button" class="pick secondary" (click)="asking.set(null)" [attr.aria-label]="'common.cancel' | t">✕</button>
      </div>
    }
    @if (typical().length && value().length < max()) {
      <div class="typical">
        <span class="muted">{{ 'skills.typical' | t }}</span>
        @for (s of typical(); track s.name) { <button type="button" (click)="add(s.name)">＋ {{ s.name }}</button> }
      </div>
    }`,
})
export class SkillsInputComponent {
  value = model<string[]>([]);
  max = input(15);
  /** The job's specialization: its typical skills are suggested first. */
  specialization = input<string | null | undefined>(null);

  private http = inject(HttpClient);
  private host = inject(ElementRef<HTMLElement>);
  text = '';
  suggestions = signal<SkillSuggestion[]>([]);
  active = signal(-1);
  asking = signal<Pending | null>(null);
  /** Skills added that aren't in the list yet (reviewed by our team). */
  fresh = signal<string[]>([]);
  private typicalAll = signal<SkillSuggestion[]>([]);
  private search$ = new Subject<string>();

  constructor() {
    this.search$.pipe(
      debounceTime(180),
      switchMap(q => (q.trim() ? this.http.get<SkillSuggestion[]>('/api/v1/skills', { params: this.params({ q: q.trim() }) }) : of([]))),
      takeUntilDestroyed(inject(DestroyRef)),
    ).subscribe(list => {
      this.suggestions.set(list.filter(s => !this.has(s.name)));
      this.active.set(this.suggestions().length ? 0 : -1);
    });
    effect(() => {
      const spec = this.specialization();
      untracked(() => {
        if (!spec) { this.typicalAll.set([]); return; }
        this.http.get<SkillSuggestion[]>('/api/v1/skills', { params: { specialization: spec } }).subscribe(l => this.typicalAll.set(l));
      });
    });
  }

  typical() { return this.typicalAll().filter(s => !this.has(s.name)).slice(0, 8); }

  focus() { (this.host.nativeElement.querySelector('input') as HTMLInputElement | null)?.focus(); }

  typed(q: string) {
    this.asking.set(null);
    if (q.includes(',')) { this.submit(q.replace(/,/g, '')); return; }
    this.search$.next(q);
  }

  /** Picked from the list (or a "did you mean"): it's a known skill. */
  add(name: string) {
    this.reset();
    if (!name || this.has(name) || this.value().length >= this.max()) return;
    this.value.set([...this.value(), name]);
  }

  /** Confirmed as a new skill. */
  addNew(text: string) {
    this.add(text);
    if (!this.fresh().includes(text)) this.fresh.set([...this.fresh(), text]);
  }

  remove(s: string) {
    this.value.set(this.value().filter(x => x !== s));
    this.fresh.set(this.fresh().filter(x => x !== s));
  }

  /** Typed text that wasn't picked from the list: ask the server what it is first. */
  private submit(raw: string) {
    const text = raw.trim().replace(/\s+/g, ' ');
    if (!text) return;
    this.suggestions.set([]);
    this.http.get<SkillCheck>('/api/v1/skills/check', { params: { name: text } }).subscribe({
      next: c => {
        if (c.match) { this.add(c.match.name); return; }
        if (!c.looksLikeTitle && !c.didYouMean.length) { this.addNew(text); return; }
        this.asking.set({ text, check: c });
      },
      error: () => this.addNew(text),
    });
  }

  key(e: KeyboardEvent) {
    const list = this.suggestions();
    if (e.key === 'Enter') {
      e.preventDefault();
      const exact = list.find(s => s.name.toLowerCase() === this.text.trim().toLowerCase());
      if (exact) this.add(exact.name);
      else if (this.active() >= 0 && list[this.active()]) this.add(list[this.active()].name);
      else this.submit(this.text);
    } else if (e.key === 'Tab' && this.text.trim()) {
      e.preventDefault();
      this.submit(this.text);
    } else if (e.key === 'Backspace' && !this.text && this.value().length) {
      this.remove(this.value()[this.value().length - 1]);
    } else if (e.key === 'ArrowDown' && list.length) {
      e.preventDefault(); this.active.set((this.active() + 1) % list.length);
    } else if (e.key === 'ArrowUp' && list.length) {
      e.preventDefault(); this.active.set((this.active() - 1 + list.length) % list.length);
    } else if (e.key === 'Escape') {
      this.suggestions.set([]); this.active.set(-1);
    }
  }

  private has(name: string) { return this.value().some(x => x.toLowerCase() === name.toLowerCase()); }

  private reset() { this.text = ''; this.suggestions.set([]); this.asking.set(null); this.active.set(-1); }

  private params(p: Record<string, string>) {
    const spec = this.specialization();
    return spec ? { ...p, specialization: spec } : p;
  }

  @HostListener('document:click', ['$event'])
  outside(e: Event) { if (!this.host.nativeElement.contains(e.target as Node)) this.suggestions.set([]); }
}
