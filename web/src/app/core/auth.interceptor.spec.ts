import { HttpClient, provideHttpClient, withInterceptors } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { provideRouter } from '@angular/router';
import { authInterceptor } from './auth.interceptor';
import { AuthService } from './auth.service';

const USER = { id: 1, role: 'CANDIDATE', username: 'sara', locale: 'ar' };

describe('authInterceptor', () => {
  let http: HttpClient;
  let ctrl: HttpTestingController;
  let auth: AuthService;

  beforeEach(() => {
    localStorage.setItem('ir.user', JSON.stringify(USER));
    TestBed.configureTestingModule({
      providers: [provideRouter([]), provideHttpClient(withInterceptors([authInterceptor])), provideHttpClientTesting()],
    });
    http = TestBed.inject(HttpClient);
    ctrl = TestBed.inject(HttpTestingController);
    auth = TestBed.inject(AuthService);
  });

  afterEach(() => {
    ctrl.verify();
    localStorage.clear();
  });

  it('after a reload (no token in memory) refreshes through the cookie and retries once', () => {
    let body: unknown;
    http.get('/api/v1/me').subscribe(b => (body = b));

    const first = ctrl.expectOne('/api/v1/me');
    expect(first.request.headers.has('Authorization')).toBeFalse();
    first.flush(null, { status: 401, statusText: 'Unauthorized' });

    const refresh = ctrl.expectOne('/api/v1/auth/refresh');
    expect(refresh.request.body).toEqual({});              // token is in the HttpOnly cookie, never in JS
    refresh.flush({ accessToken: 'new-token', expiresIn: 900, user: USER });

    const retry = ctrl.expectOne('/api/v1/me');
    expect(retry.request.headers.get('Authorization')).toBe('Bearer new-token');
    retry.flush({ ok: true });
    expect(body).toEqual({ ok: true });
    expect(auth.accessToken).toBe('new-token');
  });

  it('shares one refresh between parallel 401s', () => {
    http.get('/api/v1/a').subscribe();
    http.get('/api/v1/b').subscribe();
    ctrl.expectOne('/api/v1/a').flush(null, { status: 401, statusText: 'x' });
    ctrl.expectOne('/api/v1/b').flush(null, { status: 401, statusText: 'x' });
    ctrl.expectOne('/api/v1/auth/refresh').flush({ accessToken: 't', expiresIn: 900, user: USER });
    ctrl.expectOne('/api/v1/a').flush({});
    ctrl.expectOne('/api/v1/b').flush({});
  });

  it('signs the user out when the refresh is rejected', () => {
    let failed = false;
    http.get('/api/v1/me').subscribe({ error: () => (failed = true) });
    ctrl.expectOne('/api/v1/me').flush(null, { status: 401, statusText: 'x' });
    ctrl.expectOne('/api/v1/auth/refresh').flush(null, { status: 401, statusText: 'x' });
    expect(failed).toBeTrue();
    expect(auth.loggedIn()).toBeFalse();
    expect(localStorage.getItem('ir.user')).toBeNull();
  });

  it('does not touch other errors or public auth calls', () => {
    http.get('/api/v1/me').subscribe({ error: () => {} });
    ctrl.expectOne('/api/v1/me').flush(null, { status: 403, statusText: 'x' });
    http.post('/api/v1/auth/login', {}).subscribe({ error: () => {} });
    const login = ctrl.expectOne('/api/v1/auth/login');
    expect(login.request.headers.has('Authorization')).toBeFalse();
    login.flush(null, { status: 401, statusText: 'x' });
    ctrl.expectNone('/api/v1/auth/refresh');
  });
});
