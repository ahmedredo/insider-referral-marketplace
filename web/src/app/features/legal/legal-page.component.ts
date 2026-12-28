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
    section { border-top: 1px solid var(--line); padding-block: .75rem 1rem; }
    section h2 { margin-top: .8rem; color: var(--brand-soft-ink); }
    article { overflow-wrap: anywhere; }
    nav.toc li::marker { color: var(--brand); font-weight: 600; }
    nav.toc a:hover { color: var(--brand); }
    @media (min-width: 1040px) {
      article { max-width: 1140px; display: grid; grid-template-columns: 260px 1fr; column-gap: 4rem; padding-top: 3.5rem; }
      article > * { grid-column: 2; }
      nav.toc {
        grid-column: 1; grid-row: 1 / span 2; position: sticky; top: 96px; align-self: start;
        margin: 0; padding: 1.4rem; font-size: .9rem; max-height: calc(100dvh - 120px); overflow: auto;
      }
      nav.toc ol { columns: 1; }
      nav.toc li { padding-block: .21rem; }
      .intro { margin-bottom: 2rem; }
    }
    @media (max-width: 600px) { nav.toc ol { columns: 1; } }
  `],
  template: `
    @let d = doc();
    <article>
      <div>
        <h1>{{ d.title }}</h1>
        <p class="updated">Last updated: {{ d.updated }}</p>
        <p class="intro" [innerHTML]="fill(d.intro)"></p>
      </div>
      <nav class="toc" aria-label="Contents">
        <strong>Contents</strong>
        <ol>
          @for (s of d.sections; track s.id) { <li><a [href]="'#' + s.id" (click)="jump($event, s.id)">{{ title(s.heading) }}</a></li> }
        </ol>
      </nav>
      <div>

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
