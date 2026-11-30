import { USERNAME, suggestUsername } from './register.component';

describe('username', () => {
  it('accepts what the server accepts', () => {
    for (const ok of ['abc', 'Ahmed.Hisham_1', 'a'.repeat(30), 'sara_ali', '_x_']) expect(USERNAME.test(ok)).withContext(ok).toBeTrue();
    for (const bad of ['ab', 'a'.repeat(31), '.ahmed', 'ahmed.', 'ahmed hisham', 'a@b.com', 'أحمد', 'ah-med', '']) {
      expect(USERNAME.test(bad)).withContext(bad).toBeFalse();
    }
  });

  it('suggests one from a Google email', () => {
    expect(suggestUsername('Sara.Ali+jobs@gmail.com')).toBe('sara.alijobs');
    expect(suggestUsername('.dots.@x.com')).toBe('dots');
    expect(suggestUsername('ab@x.com')).toBe('');
    expect(suggestUsername(undefined)).toBe('');
  });
});
