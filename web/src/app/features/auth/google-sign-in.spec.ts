import { googleClaims } from './google-sign-in';

function token(payload: object) {
  const bytes = new TextEncoder().encode(JSON.stringify(payload));
  const b64 = btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  return `header.${b64}.signature`;
}

describe('googleClaims', () => {
  it('reads name and email, including non-ASCII names', () => {
    expect(googleClaims(token({ email: 'a@gmail.com', name: 'José Müller' }))).toEqual(jasmine.objectContaining({
      email: 'a@gmail.com', name: 'José Müller',
    }));
  });

  it('returns nothing for a malformed token', () => expect(googleClaims('nope')).toEqual({}));
});
