// Cache curto do cartãozinho do contato: passar o mouse de novo no
// mesmo contato (em qualquer tela) reaproveita a resposta por 1 minuto
// em vez de buscar de novo. Uma busca por contato por vez: quem chega
// enquanto a primeira ainda carrega espera a mesma promessa.
const TTL_MS = 60 * 1000;
const cache = new Map();

export const fetchContactHovercard = (contactId, fetcher, now = Date.now()) => {
  const key = String(contactId);
  const cached = cache.get(key);
  if (cached && now - cached.at < TTL_MS) return cached.promise;

  const promise = fetcher(contactId).catch(error => {
    // Erro não fica no cache: o próximo hover tenta de novo.
    if (cache.get(key)?.promise === promise) cache.delete(key);
    throw error;
  });
  cache.set(key, { at: now, promise });
  return promise;
};

export const clearContactHovercardCache = () => cache.clear();
