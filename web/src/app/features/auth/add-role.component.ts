import { Component, computed, inject, input, signal } from '@angular/core';
import { Router, RouterLink } from '@angular/router';
import { AuthService } from '../../core/auth.service';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';

/** Explains what adding the other role means, then adds it (the account keeps its current role too). */
@Component({
  selector: 'app-add-role',
  standalone: true,
  imports: [RouterLink, TranslatePipe],
  template: `
    <main class="container narrow">
      <section class="card stack">
        <h1>{{ 'mode.addTitle.' + target() | t }}</h1>
        <p>{{ 'mode.addText.' + target() | t }}</p>
        @if (error()) { <div class="notice bad">{{ error() }}</div> }
        <div class="row">
          <button (click)="add()" [disabled]="busy()">{{ 'mode.add' | t }}</button>
          <a class="btn secondary" [routerLink]="auth.homeFor()">{{ 'common.cancel' | t }}</a>
        </div>
      </section>
    </main>`,
})
export class AddRoleComponent {
  /** ?to=CANDIDATE|REFERRER */
  to = input<string>();
  auth = inject(AuthService);
  private router = inject(Router);
  private i18n = inject(I18n);
  busy = signal(false);
  error = signal('');
  target = computed<'CANDIDATE' | 'REFERRER'>(() => (this.to() === 'CANDIDATE' ? 'CANDIDATE' : 'REFERRER'));

  add() {
    this.busy.set(true);
    this.error.set('');
    const role = this.target();
    // the server adds the role; the new login holds both
    this.auth.switchRole(role).subscribe({
      // a new referrer verifies first; a new candidate uploads a CV first
      next: () => this.router.navigateByUrl(role === 'REFERRER' ? '/referrer/verification' : '/candidate/profile'),
      error: e => { this.error.set(this.i18n.error(e)); this.busy.set(false); },
    });
  }
}
