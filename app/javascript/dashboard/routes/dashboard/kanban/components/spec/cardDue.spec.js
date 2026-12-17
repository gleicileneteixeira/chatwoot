import { cardDueInfo, cardDueLabel } from '../cardDue';

describe('cardDueInfo', () => {
  const now = new Date(2026, 11, 17, 10, 0, 0);

  it('sem data não há selo', () => {
    expect(cardDueInfo(null, now)).toBeNull();
    expect(cardDueInfo('inválida', now)).toBeNull();
  });

  it('minutos e horas de hoje', () => {
    expect(cardDueInfo(new Date(2026, 11, 17, 10, 1), now)).toEqual({
      state: 'due_today',
      kind: 'minutes',
      count: 1,
    });
    expect(cardDueInfo(new Date(2026, 11, 17, 11, 0), now)).toEqual({
      state: 'due_today',
      kind: 'hours',
      count: 1,
    });
  });

  it('amanhã e dias pelo calendário', () => {
    expect(cardDueInfo(new Date(2026, 11, 18, 9, 0), now)).toEqual({
      state: 'future',
      kind: 'tomorrow',
      count: 1,
    });
    expect(cardDueInfo(new Date(2026, 11, 19, 9, 0), now)).toEqual({
      state: 'future',
      kind: 'days',
      count: 2,
    });
  });

  it('vencido em minutos, horas e dias', () => {
    expect(cardDueInfo(new Date(2026, 11, 17, 9, 30), now)).toEqual({
      state: 'overdue',
      kind: 'overdue_minutes',
      count: 30,
    });
    expect(cardDueInfo(new Date(2026, 11, 17, 8, 0), now)).toEqual({
      state: 'overdue',
      kind: 'overdue_hours',
      count: 2,
    });
    expect(cardDueInfo(new Date(2026, 11, 15, 10, 0), now)).toEqual({
      state: 'overdue',
      kind: 'overdue_days',
      count: 2,
    });
  });

  it('rótulo curto traduzido', () => {
    const t = (key, params) => `${key}:${params?.count ?? ''}`;
    const info = cardDueInfo(new Date(2026, 11, 17, 11, 0), now);
    expect(cardDueLabel(info, t)).toBe('KANBAN.DUE_SHORT_HOURS:1');
    expect(cardDueLabel(null, t)).toBe('');
  });
});
