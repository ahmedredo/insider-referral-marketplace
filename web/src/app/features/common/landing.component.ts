import { Component, inject } from '@angular/core';
import { RouterLink } from '@angular/router';
import { AuthService } from '../../core/auth.service';
import { TranslatePipe } from '../../core/i18n/i18n.service';

@Component({
  selector: 'app-landing',
  standalone: true,
  imports: [RouterLink, TranslatePipe],
  styles: [`
    .hero {
      position: relative; overflow: hidden; border-radius: var(--radius-lg); padding: 3.5rem 2rem 3rem;
      background:
        radial-gradient(900px 340px at 85% -10%, var(--brand-soft), transparent 70%),
        radial-gradient(600px 300px at -10% 110%, var(--info-soft), transparent 70%),
        var(--surface);
      border: 1px solid var(--line);
    }
    .eyebrow { display: inline-flex; align-items: center; gap: .45rem; font-size: .82rem; font-weight: 600; color: var(--brand-soft-ink);
      background: var(--brand-soft); padding: .25rem .7rem; border-radius: 999px; margin-bottom: 1rem; }
    .hero h1 { font-size: clamp(1.9rem, 4.5vw, 2.9rem); line-height: 1.12; letter-spacing: -.025em; max-width: 760px; margin-bottom: .9rem; }
    .hero p { font-size: 1.12rem; max-width: 620px; color: var(--muted); margin-bottom: 1.6rem; }
    .hero .btn { min-height: 46px; padding-inline: 1.3rem; font-size: .98rem; }
    .trust { display: flex; flex-wrap: wrap; gap: 1.25rem; margin-top: 1.75rem; color: var(--muted); font-size: .88rem; }
    .trust span { display: inline-flex; align-items: center; gap: .4rem; }
    .trust b { color: var(--good); }

    h2.section { margin: 2.5rem 0 1rem; font-size: 1.3rem; }
    .steps { display: grid; grid-template-columns: repeat(auto-fit, minmax(210px, 1fr)); gap: 1rem; padding: 0; margin: 0; list-style: none; counter-reset: s; }
    .steps li { counter-increment: s; display: flex; flex-direction: column; gap: .6rem; }
    .steps li::before {
      content: counter(s); width: 2rem; height: 2rem; border-radius: 10px; display: grid; place-items: center;
      background: var(--brand-soft); color: var(--brand-soft-ink); font-weight: 700;
    }
    .steps li span { font-weight: 600; }

    .audiences { display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 1rem; margin-top: 2.5rem; }
    .audience { display: flex; flex-direction: column; gap: .75rem; padding: 1.5rem; }
    .audience .icon { font-size: 1.6rem; }
    .audience p { color: var(--muted); flex: 1; margin: 0; }
    .audience .btn { align-self: flex-start; }
    @media (max-width: 640px) { .hero { padding: 2.25rem 1.25rem 2rem; } }
  `],
  template: `
    <main class="container">
      <section class="hero">
        <span class="eyebrow">✓ {{ 'landing.eyebrow' | t }}</span>
        <h1>{{ 'app.slogan' | t }}</h1>
        <p>{{ 'app.sloganSub' | t }}</p>
        <div class="row">
          <a class="btn" routerLink="/opportunities">{{ 'landing.cta' | t }} →</a>
          @if (!auth.loggedIn()) {
            <a class="btn secondary" routerLink="/register" [queryParams]="{ role: 'REFERRER' }">{{ 'landing.ctaReferrer' | t }}</a>
          }
        </div>
        <div class="trust">
          <span><b>✓</b> {{ 'landing.trust1' | t }}</span>
          <span><b>✓</b> {{ 'landing.trust2' | t }}</span>
          <span><b>✓</b> {{ 'landing.trust3' | t }}</span>
        </div>
      </section>

      <h2 class="section">{{ 'landing.how' | t }}</h2>
      <ol class="steps">
        <li class="card"><span>{{ 'landing.step1' | t }}</span></li>
        <li class="card"><span>{{ 'landing.step2' | t }}</span></li>
        <li class="card"><span>{{ 'landing.step3' | t }}</span></li>
        <li class="card"><span>{{ 'landing.step4' | t }}</span></li>
      </ol>

      <div class="audiences">
        <div class="card audience">
          <span class="icon" aria-hidden="true">🎯</span>
          <h2>{{ 'landing.forCandidates' | t }}</h2>
          <p>{{ 'landing.forCandidatesText' | t }}</p>
          <a class="btn secondary" [routerLink]="auth.loggedIn() ? '/opportunities' : '/register'">{{ 'landing.ctaCandidate' | t }}</a>
        </div>
        <div class="card audience">
          <span class="icon" aria-hidden="true">🤝</span>
          <h2>{{ 'landing.forReferrers' | t }}</h2>
          <p>{{ 'landing.forReferrersText' | t }}</p>
          <a class="btn secondary" [routerLink]="auth.loggedIn() ? '/referrer/post' : '/register'"
             [queryParams]="auth.loggedIn() ? {} : { role: 'REFERRER' }">{{ 'landing.ctaReferrer' | t }}</a>
        </div>
      </div>
    </main>`,
})
export class LandingComponent {
  auth = inject(AuthService);
}
