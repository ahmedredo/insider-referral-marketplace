import { HttpErrorResponse } from '@angular/common/http';
import { TestBed } from '@angular/core/testing';
import { I18n } from './i18n.service';

describe('I18n', () => {
  let i18n: I18n;

  beforeEach(() => {
    TestBed.configureTestingModule({});
    i18n = TestBed.inject(I18n);
  });

  it('is English, left to right', () => {
    expect(document.documentElement.lang).toBe('en');
    expect(document.documentElement.dir).toBe('ltr');
  });

  it('fills placeholders and falls back to the key', () => {
    expect(i18n.t('opp.remaining', { n: 3 })).toBe('3 spots left');
    expect(i18n.t('no.such.key')).toBe('no.such.key');
  });

  it('maps backend error codes to readable text', () => {
    const err = new HttpErrorResponse({ status: 409, error: { code: 'ACTIVE_REQUEST_EXISTS', message: 'x' } });
    expect(i18n.error(err)).toBe('You already have an active request for this opportunity.');
    expect(i18n.error(new HttpErrorResponse({ status: 0 }))).toBe('Cannot reach the server.');
    const unknown = new HttpErrorResponse({ status: 400, error: { code: 'SOMETHING_NEW', message: 'Server says hi' } });
    expect(i18n.error(unknown)).toBe('Server says hi');
  });

  it('formats money and dates in English', () => {
    expect(i18n.money(1250)).toBe('1,250 ' + i18n.t('common.egp'));
    expect(i18n.date('2026-01-15T10:00:00Z', false)).toContain('Jan');
  });
});
