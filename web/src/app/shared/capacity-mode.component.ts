import { Component, input, model } from '@angular/core';
import { TranslatePipe } from '../core/i18n/i18n.service';

export type CapacityMode = 'TOTAL' | 'AT_A_TIME';

/**
 * How the candidate limit works:
 * - TOTAL: stop after N candidates;
 * - AT_A_TIME: at most N in progress; each one you mark as referred opens a spot for the next.
 */
@Component({
  selector: 'app-capacity-mode',
  standalone: true,
  imports: [TranslatePipe],
  styles: [`
    :host { display: grid; gap: .4rem; }
    .choice { display: flex; gap: .55rem; align-items: flex-start; padding: .55rem .7rem; border: 1px solid var(--line);
      border-radius: var(--radius-sm); cursor: pointer; font-weight: 400; }
    .choice.on { border-color: var(--brand); background: var(--brand-soft); }
    .choice input { margin-top: .2rem; }
    .choice strong { display: block; font-size: .9rem; }
    .choice span { color: var(--muted); font-size: .82rem; }
  `],
  template: `
    <span class="field-label">{{ 'capacity.how' | t }}</span>
    @for (m of modes; track m) {
      <label class="choice" [class.on]="value() === m">
        <input type="radio" [name]="name()" [checked]="value() === m" (change)="value.set(m)">
        <div><strong>{{ 'capacity.' + m | t: { n: capacity() || 'N' } }}</strong><span>{{ 'capacity.' + m + '.hint' | t: { n: capacity() || 'N' } }}</span></div>
      </label>
    }`,
})
export class CapacityModeComponent {
  value = model<CapacityMode>('TOTAL');
  /** The number chosen, shown in the texts. */
  capacity = input<number | null | undefined>(null);
  /** Unique radio group name when several are on one page. */
  name = input('capacityMode');
  modes: CapacityMode[] = ['TOTAL', 'AT_A_TIME'];
}
