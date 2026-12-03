import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { provideRouter, Router, UrlTree } from '@angular/router';
import { PublicReferrer } from '../core/api.models';
import { roleGuard } from '../core/guards';
import { ReferrerNamePipe } from './shared';

const stats = { requestsAccepted: 0, referralsSent: 0, reachedInterview: 0, expiredWithoutAction: 0 };

describe('ReferrerNamePipe', () => {
  it('never shows an anonymous referrer by name', () => {
    TestBed.configureTestingModule({});
    const pipe = TestBed.runInInjectionContext(() => new ReferrerNamePipe());
    const anon: PublicReferrer = { displayName: 'Anonymous Data Lead', anonymous: true, roleTitle: 'Data Lead',
      verifiedProfile: true, verifiedEmployee: false, stats };
    expect(pipe.transform(anon)).toBe('Anonymous · Data Lead');
    expect(pipe.transform({ ...anon, anonymous: false, displayName: 'Sara Nabil' })).toBe('Sara Nabil');
    expect(pipe.transform({ ...anon, displayName: 'Ginger Cat' })).toBe('Ginger Cat');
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

  it('lets a user who holds both roles into either side without switching', () => {
    expect(run({ id: 4, role: 'CANDIDATE', roles: ['CANDIDATE', 'REFERRER'] }, 'REFERRER')).toBeTrue();
    expect(run({ id: 4, role: 'CANDIDATE', roles: ['CANDIDATE', 'REFERRER'] }, 'CANDIDATE')).toBeTrue();
    TestBed.inject(HttpTestingController).expectNone('/api/v1/auth/switch-role');
  });

  it('lets the right role in', () =>
    expect(run({ id: 2, role: 'REFERRER' }, 'REFERRER')).toBeTrue());
});

describe('password page', () => {
  it('is for admins only (everyone else signs in with Google)', async () => {
    const { routes } = await import('../app.routes');
    const page = routes.find(r => r.path === 'account/password');
    expect(page?.canActivate?.length).toBe(1);
    localStorage.setItem('ir.user', JSON.stringify({ id: 1, role: 'CANDIDATE', roles: ['CANDIDATE'] }));
    TestBed.resetTestingModule();
    TestBed.configureTestingModule({ providers: [provideRouter([]), provideHttpClient(), provideHttpClientTesting()] });
    const guard = page!.canActivate![0] as (...a: unknown[]) => unknown;
    const result = TestBed.runInInjectionContext(() => guard({}, {}));
    expect(result instanceof UrlTree ? TestBed.inject(Router).serializeUrl(result) : result).toBe('/opportunities');
    localStorage.clear();
  });
});
