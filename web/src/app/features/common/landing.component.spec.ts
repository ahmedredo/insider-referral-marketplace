import { TestBed } from '@angular/core/testing';
import { provideRouter } from '@angular/router';
import { SITE_LINKS } from '../../core/site-links';
import { LandingComponent } from './landing.component';

describe('Public landing page', () => {
  function render() {
    TestBed.configureTestingModule({ imports: [LandingComponent], providers: [provideRouter([])] });
    const fixture = TestBed.createComponent(LandingComponent);
    fixture.detectChanges();
    return fixture.nativeElement as HTMLElement;
  }

  it('offers the browser app and both stores at the top and bottom', () => {
    const el = render();
    for (const section of ['.hero', '#download']) {
      const links = Array.from(el.querySelectorAll<HTMLAnchorElement>(section + ' a'));
      expect(links.map(link => link.getAttribute('href'))).toEqual(
        jasmine.arrayWithExactContents([SITE_LINKS.googlePlay, SITE_LINKS.appStore, '/app/'])
      );
      for (const link of links.filter(link => link.target === '_blank')) {
        expect(link.relList.contains('noopener')).toBeTrue();
      }
    }
  });

  it('keeps legal pages and the configured LinkedIn page accessible', () => {
    const el = render();
    const links = Array.from(el.querySelectorAll('footer a'), link => link.getAttribute('href'));
    expect(links).toContain('/privacy');
    expect(links).toContain('/terms');
    if (SITE_LINKS.linkedin) expect(links).toContain(SITE_LINKS.linkedin);
  });
});
