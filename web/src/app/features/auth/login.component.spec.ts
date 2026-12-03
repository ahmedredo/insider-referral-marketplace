import { provideHttpClient } from '@angular/common/http';
import { provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { ActivatedRoute, convertToParamMap, provideRouter } from '@angular/router';
import { AuthService } from '../../core/auth.service';
import { LoginComponent } from './login.component';

/** Everyone signs in with Google; the username + password form is only at the hidden /login?admin=1. */
describe('LoginComponent', () => {
  function render(query: Record<string, string>) {
    TestBed.resetTestingModule();
    TestBed.configureTestingModule({
      imports: [LoginComponent],
      providers: [provideRouter([]), provideHttpClient(), provideHttpClientTesting(),
        { provide: ActivatedRoute, useValue: { snapshot: { queryParamMap: convertToParamMap(query) } } }],
    });
    const f = TestBed.createComponent(LoginComponent);
    f.detectChanges();
    return f.nativeElement as HTMLElement;
  }

  it('shows no admin sign-in link or password field', () => {
    const el = render({});
    expect(el.querySelector('input[type=password]')).toBeNull();
    expect(el.textContent).not.toMatch(/admin sign-in/i);
  });

  it('keeps the emergency username + password form at /login?admin=1', () => {
    const el = render({ admin: '1' });
    expect(el.querySelector('input[formcontrolname=username]')).not.toBeNull();
    expect(el.querySelector('input[type=password]')).not.toBeNull();
  });
});

describe('AuthService.homeFor', () => {
  it('sends a Google-signed-in admin to the admin home', () => {
    TestBed.resetTestingModule();
    TestBed.configureTestingModule({ providers: [provideRouter([]), provideHttpClient(), provideHttpClientTesting()] });
    const auth = TestBed.inject(AuthService);
    expect(auth.homeFor({ id: 9, role: 'ADMIN', roles: ['ADMIN'], username: 'boss', email: 'boss@gmail.com' } as never)).toBe('/admin/stats');
  });
});
