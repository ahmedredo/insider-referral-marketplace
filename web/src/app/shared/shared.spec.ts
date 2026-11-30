import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { provideRouter, Router, UrlTree } from '@angular/router';
import { Observable, firstValueFrom } from 'rxjs';
import { PublicReferrer } from '../core/api.models';
import { roleGuard } from '../core/guards';
import { I18n } from '../core/i18n/i18n.service';
import { ReferrerNamePipe } from './shared';

const stats = { requestsAccepted: 0, referralsSent: 0, reachedInterview: 0, ratingCount: 0, expiredWithoutAction: 0 };

describe('ReferrerNamePipe', () => {
  it('never shows an anonymous referrer by name, in either language', () => {
    TestBed.configureTestingModule({});
    const i18n = TestBed.inject(I18n);
    const pipe = TestBed.runInInjectionContext(() => new ReferrerNamePipe());
    const anon: PublicReferrer = { displayName: 'Anonymous Data Lead', anonymous: true, roleTitle: 'Data Lead',
      verifiedProfile: true, verifiedEmployee: false, stats };
    i18n.lang.set('ar');
    expect(pipe.transform(anon)).toBe('مجهول · Data Lead');
    i18n.lang.set('en');
    expect(pipe.transform(anon)).toBe('Anonymous · Data Lead');
    expect(pipe.transform({ ...anon, anonymous: false, displayName: 'Sara Nabil' })).toBe('Sara Nabil');
  });
});

describe('roleGuard', () => {
  function run(user: object | null, role: 'CANDIDATE' | 'REFERRER' | 'ADMIN') {
    localStorage.clear();
    if (user) localStorage.setItem('ir.user', JSON.stringify(user));
    TestBed.resetTestingModule();
    TestBed.configureTestingModule({ providers: [provideRouter([]), provideHttpClient(), provideHttpClientTesting()] });
    const result = TestBed.runInInjectionContext(() => roleGuard(role)({} as never, {} as never));
    const router = TestBed.inject(Router);
    return result instanceof UrlTree ? router.serializeUrl(result) : result;
  }

  afterEach(() => localStorage.clear());

  it('sends guests to login', () => expect(run(null, 'CANDIDATE')).toBe('/login'));
  it('keeps other roles out', () =>
    expect(run({ id: 1, role: 'CANDIDATE' }, 'ADMIN')).toBe('/opportunities'));
  it('keeps a single-role user out of the other role', () =>
    expect(run({ id: 3, role: 'CANDIDATE', roles: ['CANDIDATE'] }, 'REFERRER')).toBe('/opportunities'));

  it('switches a user who holds both roles to the one the page needs', async () => {
    const result = run({ id: 4, role: 'CANDIDATE', roles: ['CANDIDATE', 'REFERRER'] }, 'REFERRER') as unknown as Observable<boolean>;
    const done = firstValueFrom(result);
    const http = TestBed.inject(HttpTestingController);
    const req = http.expectOne('/api/v1/auth/switch-role');
    expect(req.request.body).toEqual({ role: 'REFERRER' });
    req.flush({ accessToken: 'a', expiresIn: 900, user: { id: 4, role: 'REFERRER', roles: ['CANDIDATE', 'REFERRER'], username: 'x', locale: 'ar' } });
    expect(await done).toBeTrue();
  });

  it('lets the right role in', () =>
    expect(run({ id: 2, role: 'REFERRER' }, 'REFERRER')).toBeTrue());
});
