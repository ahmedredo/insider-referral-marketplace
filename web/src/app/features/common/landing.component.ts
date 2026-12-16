import { Component, inject } from '@angular/core';
import { NgTemplateOutlet } from '@angular/common';
import { RouterLink } from '@angular/router';
import { I18n, TranslatePipe } from '../../core/i18n/i18n.service';
import { SITE_LINKS } from '../../core/site-links';
import { LogoComponent } from '../../shared/logo.component';

type Store = 'play' | 'apple';

/**
 * The public home: one job, getting people to download the app. What the app does in one line, the two store
 * buttons (the one for the visitor's phone first), three reasons, three steps to start, and our LinkedIn page.
 * Store and LinkedIn links live in core/site-links.ts.
 */
@Component({
  selector: 'app-landing',
  standalone: true,
  imports: [TranslatePipe, NgTemplateOutlet, LogoComponent, RouterLink],
  styles: [`
    :host { display: block; }
    .wrap { max-width: 1120px; margin-inline: auto; padding: 1.25rem 1rem 0; }

    .hero { display: grid; grid-template-columns: minmax(0, 1.1fr) minmax(0, .9fr); gap: 2.5rem; align-items: center;
      padding: 3.2rem 2.4rem; border-radius: 28px; border: 1px solid var(--line); overflow: hidden;
      background: radial-gradient(900px 380px at 100% -20%, var(--brand-soft), transparent 70%),
                  radial-gradient(700px 320px at -10% 120%, var(--info-soft), transparent 70%), var(--surface); }
    .app-id { display: flex; align-items: center; gap: .8rem; }
    .app-id app-logo { border-radius: 14px; box-shadow: 0 0 0 1px var(--line), 0 10px 24px -10px var(--brand); }
    .app-id strong { display: block; font-size: 1.05rem; }
    .app-id div span { color: var(--muted); font-size: .85rem; }
    .hero h1 { font-size: clamp(2rem, 4.6vw, 3.1rem); line-height: 1.08; letter-spacing: -.03em; margin: 1.3rem 0 .9rem; }
    .hero .lead { font-size: 1.12rem; color: var(--muted); margin: 0 0 1.8rem; max-width: 540px; }
    .free { margin-top: .9rem; color: var(--muted); font-size: .85rem; }

    .stores { display: flex; flex-wrap: wrap; gap: .7rem; }
    .store { display: inline-flex; align-items: center; gap: .7rem; padding: .6rem 1.15rem .6rem .9rem; min-width: 190px; border-radius: 14px;
      background: #111; color: #fff; border: 1px solid #333; text-decoration: none; transition: transform .12s, box-shadow .12s; }
    .store:hover { text-decoration: none; transform: translateY(-2px); box-shadow: 0 10px 24px rgb(0 0 0 / .22); }
    .store svg { width: 30px; height: 30px; flex: none; }
    .store small { display: block; font-size: .68rem; opacity: .8; line-height: 1.1; }
    .store strong { display: block; font-size: 1.15rem; line-height: 1.15; letter-spacing: -.01em; }

    .phone { justify-self: center; width: 270px; aspect-ratio: 9 / 18.5; border-radius: 38px; padding: 12px; background: #0f172a;
      box-shadow: 0 30px 60px -20px rgb(15 23 42 / .45); transform: rotate(3deg); }
    .screen { height: 100%; border-radius: 28px; background: var(--bg); padding: 1.1rem .8rem; display: flex; flex-direction: column; gap: .6rem; overflow: hidden; }
    .notch { width: 72px; height: 6px; border-radius: 99px; background: var(--line); align-self: center; margin-bottom: .3rem; }
    .mini { background: var(--surface); border: 1px solid var(--line); border-radius: 14px; padding: .7rem .75rem; font-size: .78rem; display: flex; flex-direction: column; gap: .3rem; }
    .mini b { font-size: .86rem; }
    .pill { align-self: flex-start; font-size: .68rem; font-weight: 700; padding: .12rem .5rem; border-radius: 99px; }
    .pill.good { background: var(--good-soft); color: var(--good); }
    .pill.info { background: var(--info-soft); color: var(--info); }
    .bubble { align-self: flex-start; max-width: 85%; background: var(--surface-2); border-radius: 14px 14px 14px 4px; padding: .5rem .65rem; font-size: .76rem; }
    .bubble.me { align-self: flex-end; background: var(--brand); color: var(--brand-ink); border-radius: 14px 14px 4px 14px; }

    section.block { margin-top: 3.2rem; }
    .block > h2 { font-size: clamp(1.35rem, 2.6vw, 1.8rem); letter-spacing: -.02em; margin: 0 0 1.4rem; text-align: center; }
    .why { display: grid; grid-template-columns: repeat(auto-fit, minmax(230px, 1fr)); gap: 1rem; }
    .why .card { display: flex; flex-direction: column; gap: .45rem; padding: 1.4rem; }
    .why .ic { font-size: 1.7rem; }
    .why p { margin: 0; color: var(--muted); font-size: .93rem; }

    .steps { display: grid; grid-template-columns: repeat(auto-fit, minmax(230px, 1fr)); gap: 1rem; list-style: none; padding: 0; margin: 0; counter-reset: s; }
    .steps li { counter-increment: s; display: flex; gap: .9rem; align-items: flex-start; padding: 1.3rem; }
    .steps li::before { content: counter(s); flex: none; width: 2.2rem; height: 2.2rem; border-radius: 50%; display: grid; place-items: center;
      font-weight: 800; background: var(--brand); color: var(--brand-ink); }
    .steps strong { display: block; margin-bottom: .2rem; }
    .steps span { color: var(--muted); font-size: .92rem; }

    .cta { display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: 1.5rem; align-items: center; padding: 2.2rem 2.4rem; border-radius: 28px;
      background: linear-gradient(135deg, var(--brand), var(--brand-hover)); color: var(--brand-ink); }
    .cta h2 { margin: 0 0 .35rem; font-size: clamp(1.35rem, 2.6vw, 1.8rem); color: inherit; text-align: start; }
    .cta p { margin: 0; opacity: .9; }

    .linkedin { display: flex; flex-wrap: wrap; gap: 1rem; align-items: center; justify-content: space-between; padding: 1.3rem 1.6rem; }
    .linkedin .who { display: flex; gap: .9rem; align-items: center; }
    .in { width: 3rem; height: 3rem; border-radius: 10px; background: #0a66c2; color: #fff; font-weight: 800; font-size: 1.35rem;
      display: grid; place-items: center; font-family: Arial, sans-serif; flex: none; }
    .btn.li { background: #0a66c2; border-color: #0a66c2; color: #fff; }

    footer { margin-top: 3.2rem; border-top: 1px solid var(--line); }
    footer .wrap { display: flex; flex-wrap: wrap; gap: 1rem 2rem; align-items: center; justify-content: space-between; padding-block: 1.5rem 2rem; }
    footer nav { display: flex; flex-wrap: wrap; gap: 1.2rem; }
    footer a { color: var(--muted); font-size: .9rem; }

    @media (max-width: 860px) {
      .hero { grid-template-columns: 1fr; padding: 2.2rem 1.3rem; }
      .phone { display: none; }
      .cta { grid-template-columns: 1fr; padding: 1.7rem 1.3rem; }
      .store { flex: 1 1 190px; justify-content: center; }
    }
  `],
  template: `
    <div class="wrap">
      <section class="hero">
        <div>
          <div class="app-id">
            <app-logo [size]="56" />
            <div><strong>{{ 'app.name' | t }}</strong><span>{{ 'app.sloganSub' | t }}</span></div>
          </div>
          <h1>{{ 'dl.title' | t }}</h1>
          <p class="lead">{{ 'dl.lead' | t }}</p>
          <ng-container *ngTemplateOutlet="stores" />
          <p class="free">{{ 'dl.free' | t }}</p>
        </div>
        <div class="phone" aria-hidden="true">
          <div class="screen">
            <span class="notch"></span>
            <div class="mini"><span class="pill good">{{ 'status.REFERRED' | t }} ✓</span><b>{{ 'home.demo.job' | t }}</b><span class="muted">{{ 'home.demo.company' | t }}</span></div>
            <div class="bubble">{{ 'home.demo.msg1' | t }}</div>
            <div class="bubble me">{{ 'home.demo.msg2' | t }}</div>
            <div class="mini"><span class="pill info">{{ 'status.UNDER_REVIEW' | t }}</span><b>{{ 'home.demo.job2' | t }}</b><span class="muted">{{ 'home.demo.company2' | t }}</span></div>
          </div>
        </div>
      </section>

      <section class="block">
        <h2>{{ 'dl.whyTitle' | t }}</h2>
        <div class="why">
          <div class="card"><span class="ic" aria-hidden="true">🛡️</span><strong>{{ 'landing.trust1' | t }}</strong><p>{{ 'home.trust1' | t }}</p></div>
          <div class="card"><span class="ic" aria-hidden="true">💸</span><strong>{{ 'landing.trust2' | t }}</strong><p>{{ 'home.trust2' | t }}</p></div>
          <div class="card"><span class="ic" aria-hidden="true">💬</span><strong>{{ 'dl.why3' | t }}</strong><p>{{ 'dl.why3Text' | t }}</p></div>
        </div>
      </section>

      <section class="block">
        <h2>{{ 'dl.stepsTitle' | t }}</h2>
        <ol class="steps">
          <li class="card"><div><strong>{{ 'dl.step1' | t }}</strong><span>{{ 'dl.step1Text' | t }}</span></div></li>
          <li class="card"><div><strong>{{ 'dl.step2' | t }}</strong><span>{{ 'dl.step2Text' | t }}</span></div></li>
          <li class="card"><div><strong>{{ 'dl.step3' | t }}</strong><span>{{ 'dl.step3Text' | t }}</span></div></li>
        </ol>
      </section>

      <section class="block cta">
        <div>
          <h2>{{ 'home.appsTitle' | t }}</h2>
          <p>{{ 'dl.ctaText' | t }}</p>
        </div>
        <ng-container *ngTemplateOutlet="stores" />
      </section>

      @if (links.linkedin) {
        <section class="block card linkedin">
          <div class="who">
            <span class="in" aria-hidden="true">in</span>
            <div><strong>{{ 'home.linkedinTitle' | t }}</strong><div class="muted small">{{ 'home.linkedinText' | t }}</div></div>
          </div>
          <a class="btn li" [href]="links.linkedin" target="_blank" rel="noopener">{{ 'home.linkedinFollow' | t }} ↗</a>
        </section>
      }
    </div>

    <footer>
      <div class="wrap">
        <span class="muted small">© {{ year }} {{ 'app.name' | t }}</span>
        <nav [attr.aria-label]="'home.footer' | t">
          <a [href]="links.googlePlay" target="_blank" rel="noopener">Google Play</a>
          <a [href]="links.appStore" target="_blank" rel="noopener">App Store</a>
          @if (links.linkedin) { <a [href]="links.linkedin" target="_blank" rel="noopener">LinkedIn</a> }
          <a routerLink="/privacy">{{ 'legal.privacy' | t }}</a>
          <a routerLink="/terms">{{ 'legal.terms' | t }}</a>
        </nav>
      </div>
    </footer>

    <ng-template #stores>
      <div class="stores">
        @for (s of order; track s) {
          @if (s === 'play') {
            <a class="store" [href]="links.googlePlay" target="_blank" rel="noopener" [attr.aria-label]="i18n.t('dl.getOn', { store: 'Google Play' })">
              <svg viewBox="0 0 24 24" aria-hidden="true"><path fill="#34A853" d="M3.6 2.3 13.4 12l-9.8 9.7c-.4-.2-.6-.7-.6-1.2V3.5c0-.5.2-1 .6-1.2Z"/><path fill="#FBBC04" d="m16.8 15.4-3.4-3.4 3.4-3.4 3.9 2.2c1 .6 1 1.9 0 2.4l-3.9 2.2Z"/><path fill="#EA4335" d="M13.4 12 3.6 21.7c.4.2.9.2 1.4-.1l11.8-6.2-3.4-3.4Z"/><path fill="#4285F4" d="M13.4 12 16.8 8.6 5 2.4c-.5-.3-1-.3-1.4-.1L13.4 12Z"/></svg>
              <span><small>{{ 'home.getItOn' | t }}</small><strong>Google Play</strong></span>
            </a>
          } @else {
            <a class="store" [href]="links.appStore" target="_blank" rel="noopener" [attr.aria-label]="i18n.t('dl.getOn', { store: 'App Store' })">
              <svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><rect x="2.5" y="2.5" width="19" height="19" rx="5" stroke-width="1.6"/><path d="M12 6.5 8 15.5M12 6.5l4 9M7 13.2h10M6.4 16.6l.9-1.6"/></svg>
              <span><small>{{ 'home.downloadOn' | t }}</small><strong>App Store</strong></span>
            </a>
          }
        }
        <!-- the same app in the browser (phones and laptops) -->
        <a class="store web" href="/app/" [attr.aria-label]="'home.useInBrowser' | t">
          <svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><circle cx="12" cy="12" r="9.5"/><path d="M2.5 12h19M12 2.5c2.6 2.7 3.8 6 3.8 9.5s-1.2 6.8-3.8 9.5c-2.6-2.7-3.8-6-3.8-9.5S9.4 5.2 12 2.5Z"/></svg>
          <span><small>{{ 'home.orUse' | t }}</small><strong>{{ 'home.inBrowser' | t }}</strong></span>
        </a>
      </div>
    </ng-template>`,
})
export class LandingComponent {
  i18n = inject(I18n);
  links = SITE_LINKS;
  year = new Date().getFullYear();
  /** The visitor's own store first: App Store on iPhone / iPad, Google Play otherwise. */
  order: Store[] = /iPhone|iPad|iPod|Macintosh/.test(navigator.userAgent) && !/Android/.test(navigator.userAgent)
    ? ['apple', 'play'] : ['play', 'apple'];
}
