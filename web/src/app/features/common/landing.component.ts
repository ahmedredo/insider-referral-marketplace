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
  styleUrl: './landing.component.scss',
  template: `
    <main>
      <section class="wrap hero">
        <div class="intro">
          <h1>{{ 'dl.title' | t }}<br>
            <span>{{ 'dl.accent' | t }}
              <svg viewBox="0 0 240 20" preserveAspectRatio="none" aria-hidden="true">
                <path fill="currentColor" d="M1 15Q89 -5 231 6L239 10Q93 6 5 20Z"/>
              </svg>
            </span>
          </h1>
          <p class="lead">{{ 'dl.lead' | t }}</p>
          <ng-container *ngTemplateOutlet="stores" />
          <p class="free">{{ 'dl.free' | t }}</p>
        </div>
        <img src="next-step.webp" width="1402" height="1122" fetchpriority="high" alt="">
      </section>

      <section id="why">
        <div class="wrap">
          <h2>{{ 'dl.whyTitle' | t }}</h2>
          <div class="benefits">
            @for (item of benefits; track item.name) {
              <div>
                <svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path [attr.d]="item.icon"/></svg>
                <h3>{{ item.name | t }}</h3>
                <p>{{ item.detail | t }}</p>
              </div>
            }
          </div>
        </div>
      </section>

      <section id="steps" class="wrap">
        <div>
          <h2>{{ 'dl.stepsTitle' | t }}</h2>
          <ol>
            @for (n of [1, 2, 3]; track n) {
              <li><h3>{{ 'dl.step' + n | t }}</h3><p>{{ 'dl.step' + n + 'Text' | t }}</p></li>
            }
          </ol>
        </div>
        <div class="demo" aria-hidden="true">
          <div class="sample card">
            <div class="row"><app-logo [size]="30" /><strong>{{ 'home.demo.job' | t }}</strong>
              <span class="badge" data-tone="good">✓ {{ 'status.REFERRED' | t }}</span></div>
            <p>{{ 'home.demo.company' | t }}</p>
            <div class="bubble">{{ 'home.demo.msg1' | t }}</div>
            <div class="bubble mine">{{ 'home.demo.msg2' | t }}</div>
          </div>
          <div class="sample card">
            <div class="row"><strong>{{ 'home.demo.job2' | t }}</strong><span class="badge">{{ 'status.UNDER_REVIEW' | t }}</span></div>
            <p>{{ 'home.demo.company2' | t }}</p>
          </div>
        </div>
      </section>

      <div class="wrap">
        <section id="download">
          <div>
            <h2>{{ 'home.appsTitle' | t }}</h2>
            <p>{{ 'dl.ctaText' | t }}</p>
          </div>
          <ng-container *ngTemplateOutlet="stores" />
        </section>
        @if (links.linkedin) {
          <section class="linkedin">
            <div class="who">
              <span class="in" aria-hidden="true">in</span>
              <div><strong>{{ 'home.linkedinTitle' | t }}</strong><div class="muted small">{{ 'home.linkedinText' | t }}</div></div>
            </div>
            <a class="btn li" [href]="links.linkedin" target="_blank" rel="noopener">{{ 'home.linkedinFollow' | t }} ↗</a>
          </section>
        }
      </div>
    </main>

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
        <a class="browser" href="/app/">{{ 'home.useInBrowser' | t }} <span aria-hidden="true">→</span></a>
      </div>
    </ng-template>`,
})
export class LandingComponent {
  readonly benefits = [
    { name: 'dl.trust1', detail: 'home.trust1', icon: 'M12 2 3.5 5.5V11c0 6 5.5 10 8.5 11 3-1 8.5-5 8.5-11V5.5L12 2ZM8 12l3 3 5-6' },
    { name: 'dl.trust2', detail: 'home.trust2', icon: 'M3 7V6a2 2 0 0 1 2-2h13v3M3 6v12a2 2 0 0 0 2 2h15V7H5Q3 7 3 6ZM21 11h-5a2.5 2.5 0 0 0 0 5h5z' },
    { name: 'dl.chat', detail: 'dl.why3Text', icon: 'M21.5 11.5a9.5 9.5 0 0 1-14 8.4L2 22l1.8-5.5A9.5 9.5 0 1 1 21.5 11.5ZM8 10h8M8 14h5' },
  ];
  i18n = inject(I18n);
  links = SITE_LINKS;
  year = new Date().getFullYear();
  /** The visitor's own store first: App Store on iPhone / iPad, Google Play otherwise. */
  order: Store[] = /iPhone|iPad|iPod|Macintosh/.test(navigator.userAgent) && !/Android/.test(navigator.userAgent)
    ? ['apple', 'play'] : ['play', 'apple'];
}
