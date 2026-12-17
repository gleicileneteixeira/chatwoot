import { mergeCardNotes, noteTime } from '../cardNotesMerge';

describe('mergeCardNotes', () => {
  it('junta nota do contato e privada, mais nova primeiro', () => {
    const merged = mergeCardNotes(
      [{ id: 1, createdAt: '2026-12-17T10:00:00Z' }],
      [{ id: 9, created_at: 1797505200 }] // 2026-12-17T11:00:00Z
    );
    expect(merged.map(item => item.kind)).toEqual(['private', 'contact']);
  });

  it('não duplica ao recarregar a mesma lista', () => {
    const contact = [{ id: 1, createdAt: '2026-12-17T10:00:00Z' }];
    const priv = [{ id: 9, created_at: 1797505200 }];
    const once = mergeCardNotes(contact, priv);
    const twice = mergeCardNotes([...contact, ...contact], [...priv, ...priv]);
    expect(twice).toHaveLength(once.length);
  });

  it('mesmo id em tipos diferentes não colide', () => {
    const merged = mergeCardNotes(
      [{ id: 5, createdAt: '2026-12-17T10:00:00Z' }],
      [{ id: 5, created_at: 1797501600 }]
    );
    expect(merged).toHaveLength(2);
  });

  it('sem data vai para o fim e listas vazias não quebram', () => {
    expect(mergeCardNotes([], [])).toEqual([]);
    expect(noteTime({})).toBe(0);
    const merged = mergeCardNotes(
      [{ id: 1 }],
      [{ id: 2, created_at: 1797501600 }]
    );
    expect(merged[0].kind).toBe('private');
  });
});
