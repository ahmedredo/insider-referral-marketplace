import { Component, computed, inject, input } from '@angular/core';
import { ViewportScroller } from '@angular/common';
import { RouterLink } from '@angular/router';
import { SITE_LINKS } from '../../core/site-links';
import { LegalDoc, PRIVACY, TERMS } from './legal-content';

/** /privacy and /terms: public pages (the stores need their links), also opened from the app. */
@Component({
  selector: 'app-legal-page',
  standalone: true,
  imports: [RouterLink],
  styles: [`
    article { max-width: 760px; margin: 0 auto; padding: 2.2rem 1.2rem 3.5rem; line-height: 1.7; }
    h1 { font-size: clamp(1.8rem, 4vw, 2.4rem); letter-spacing: -.02em; margin: 0 0 .3rem; }
    .updated { color: var(--muted); font-size: .9rem; margin: 0 0 1.4rem; }
    .intro { font-size: 1.06rem; }
    nav.toc { border: 1px solid var(--line); border-radius: 14px; background: var(--surface); padding: 1rem 1.2rem; margin: 1.6rem 0 2rem; }
    nav.toc strong { display: block; margin-bottom: .4rem; }
    nav.toc ol { margin: 0; padding-inline-start: 1.1rem; columns: 2; column-gap: 2rem; }
    nav.toc li { break-inside: avoid; padding: .1rem 0; }
    nav.toc a { color: var(--muted); }
    h2 { font-size: 1.2rem; margin: 2rem 0 .5rem; }
    ul { padding-inline-start: 1.2rem; }
    li { margin: .3rem 0; }
    .other { margin-top: 2.6rem; padding-top: 1.2rem; border-top: 1px solid var(--line); display: flex; gap: 1.2rem; flex-wrap: wrap; }
    @media (max-width: 600px) { nav.toc ol { columns: 1; } }
  `],
  template: `
    @let d = doc();
    <article>
      <h1>{{ d.title }}</h1>
      <p class="updated">Last updated: {{ d.updated }}</p>
      <p class="intro" [innerHTML]="fill(d.intro)"></p>

      <nav class="toc" aria-label="Contents">
        <strong>Contents</strong>
        <ol>
          @for (s of d.sections; track s.id) { <li><a [href]="'#' + s.id" (click)="jump($event, s.id)">{{ title(s.heading) }}</a></li> }
        </ol>
      </nav>

      @for (s of d.sections; track s.id) {
        <section [id]="s.id">
          <h2>{{ s.heading }}</h2>
          @for (b of s.blocks; track $index) {
            @if (isList(b)) {
              <ul>@for (item of b; track $index) { <li [innerHTML]="fill(item)"></li> }</ul>
            } @else {
              <p [innerHTML]="fill(b)"></p>
            }
          }
        </section>
      }

      <div class="other">
        @if (kind() === 'privacy') { <a routerLink="/terms">Terms of Use →</a> } @else { <a routerLink="/privacy">Privacy Policy →</a> }
        <a routerLink="/">ProLink home</a>
      </div>
    </article>`,
})
export class LegalPageComponent {
  private scroller = inject(ViewportScroller);
  /** from the route's data */
  kind = input<'privacy' | 'terms'>('privacy');
  doc = computed<LegalDoc>(() => (this.kind() === 'terms' ? TERMS : PRIVACY));

  isList(b: string | string[]): b is string[] { return Array.isArray(b); }
  /** "3. Who can see your data" -> "Who can see your data" (the list numbers it already) */
  title(h: string) { return h.replace(/^\d+\.\s*/, ''); }

  /** Our own fixed texts with the company name and the support email filled in (escaped; the email becomes a link). */
  fill(text: string): string {
    const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
    const email = SITE_LINKS.supportEmail.trim();
    const mail = email
      ? `<a href="mailto:${esc(email)}">${esc(email)}</a>`
      : '<span class="placeholder">[support email]</span>';
    return esc(text).replace(/\{operator\}/g, esc(SITE_LINKS.operator)).replace(/\{email\}/g, mail);
  }

  /** In-page links: scroll without changing the route (the app uses path routing, so a bare #id would go home). */
  jump(e: Event, id: string) {
    e.preventDefault();
    this.scroller.scrollToAnchor(id);   // stops below the sticky header (offset set in AppComponent)
    history.replaceState(null, '', `${location.pathname}#${id}`);
  }
}
