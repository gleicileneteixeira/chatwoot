// Tempo curto do selo de tarefa/agendamento do card, estilo do
// exemplo que ela aprovou: símbolo minimalista + "1m", "1h",
// "Amanhã", "2d". Sem data (ou data inválida) não há selo: sem
// tarefa/agendamento, nada aparece no card.
// Retorna { state, kind, count } — quem mostra traduz o kind:
// state: 'overdue' | 'due_today' | 'future' (cor da urgência)
// kind: 'minutes' | 'hours' | 'tomorrow' | 'days' |
//       'overdue_minutes' | 'overdue_hours' | 'overdue_days'
export const cardDueInfo = (scheduledAt, now = new Date()) => {
  if (!scheduledAt) return null;
  const due = new Date(scheduledAt);
  if (Number.isNaN(due.getTime())) return null;

  const diffMs = due.getTime() - now.getTime();
  const startOfDay = date =>
    new Date(date.getFullYear(), date.getMonth(), date.getDate());
  const calendarDays = Math.round(
    (startOfDay(due) - startOfDay(now)) / 86_400_000
  );

  if (diffMs < 0) {
    const absMinutes = Math.floor(-diffMs / 60_000);
    if (absMinutes < 60) {
      return {
        state: 'overdue',
        kind: 'overdue_minutes',
        count: Math.max(absMinutes, 1),
      };
    }
    const absHours = Math.floor(-diffMs / 3_600_000);
    if (absHours < 24) {
      return { state: 'overdue', kind: 'overdue_hours', count: absHours };
    }
    return {
      state: 'overdue',
      kind: 'overdue_days',
      count: Math.max(-calendarDays, 1),
    };
  }

  const diffMinutes = Math.floor(diffMs / 60_000);
  if (diffMinutes < 60) {
    return {
      state: calendarDays === 0 ? 'due_today' : 'future',
      kind: 'minutes',
      count: Math.max(diffMinutes, 1),
    };
  }
  if (calendarDays === 0) {
    return {
      state: 'due_today',
      kind: 'hours',
      count: Math.floor(diffMs / 3_600_000),
    };
  }
  if (calendarDays === 1) {
    return { state: 'future', kind: 'tomorrow', count: 1 };
  }
  return { state: 'future', kind: 'days', count: calendarDays };
};

// Texto curto já traduzido pelo chamador (t do vue-i18n).
export const cardDueLabel = (info, t) => {
  if (!info) return '';
  switch (info.kind) {
    case 'minutes':
      return t('KANBAN.DUE_SHORT_MINUTES', { count: info.count });
    case 'hours':
      return t('KANBAN.DUE_SHORT_HOURS', { count: info.count });
    case 'tomorrow':
      return t('KANBAN.POSTPONE_TOMORROW');
    case 'days':
      return t('KANBAN.DUE_SHORT_DAYS', { count: info.count });
    case 'overdue_minutes':
      return t('KANBAN.OVERDUE_SHORT_MINUTES', { count: info.count });
    case 'overdue_hours':
      return t('KANBAN.OVERDUE_SHORT_HOURS', { count: info.count });
    case 'overdue_days':
      return t('KANBAN.OVERDUE_SHORT_DAYS', { count: info.count });
    default:
      return '';
  }
};

// Cor do selo pela urgência, mesma nos dois cards (Leads e Negócios).
export const cardDueClass = state => {
  if (state === 'overdue')
    return 'bg-red-100 text-red-800 dark:bg-red-900/60 dark:text-red-200';
  if (state === 'due_today')
    return 'bg-amber-100 text-amber-800 dark:bg-amber-900/60 dark:text-amber-200';
  return 'bg-green-100 text-green-800 dark:bg-green-900/60 dark:text-green-200';
};
