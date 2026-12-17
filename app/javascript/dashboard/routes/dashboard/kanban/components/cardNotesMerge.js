// Relação única do bloquinho: notas do contato + notas privadas
// das conversas dele, juntas e ordenadas da mais nova para a mais
// antiga. Sem duplicar ao recarregar: cada item tem chave única
// (tipo + id) e a lista é refeita do zero a cada abertura.
export const noteTime = note => {
  const raw = note?.createdAt ?? note?.created_at;
  if (!raw) return 0;
  // Mensagem privada vem em epoch (segundos); nota do contato, ISO.
  return typeof raw === 'number' ? raw * 1000 : new Date(raw).getTime() || 0;
};

export const mergeCardNotes = (contactNotes = [], privateNotes = []) => {
  const byKey = new Map();
  (contactNotes || []).forEach(note => {
    if (note?.id == null) return;
    byKey.set(`contact-${note.id}`, { kind: 'contact', note });
  });
  (privateNotes || []).forEach(note => {
    if (note?.id == null) return;
    byKey.set(`private-${note.id}`, { kind: 'private', note });
  });
  return [...byKey.values()].sort(
    (a, b) => noteTime(b.note) - noteTime(a.note)
  );
};
