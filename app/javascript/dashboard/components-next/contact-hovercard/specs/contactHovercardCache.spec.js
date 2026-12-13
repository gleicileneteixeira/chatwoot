import {
  fetchContactHovercard,
  clearContactHovercardCache,
} from '../contactHovercardCache';

describe('fetchContactHovercard', () => {
  beforeEach(() => clearContactHovercardCache());

  it('reaproveita a mesma busca dentro de 1 minuto', async () => {
    const fetcher = vi.fn().mockResolvedValue({ data: { contact: {} } });

    const first = fetchContactHovercard(7, fetcher, 1000);
    const second = fetchContactHovercard(7, fetcher, 2000);

    expect(second).toBe(first);
    await first;
    expect(fetcher).toHaveBeenCalledTimes(1);
  });

  it('busca de novo depois que o cache vence', async () => {
    const fetcher = vi.fn().mockResolvedValue({ data: {} });

    await fetchContactHovercard(7, fetcher, 1000);
    await fetchContactHovercard(7, fetcher, 1000 + 61 * 1000);

    expect(fetcher).toHaveBeenCalledTimes(2);
  });

  it('não guarda erro no cache', async () => {
    const fetcher = vi
      .fn()
      .mockRejectedValueOnce(new Error('falhou'))
      .mockResolvedValueOnce({ data: {} });

    await expect(fetchContactHovercard(7, fetcher, 1000)).rejects.toThrow(
      'falhou'
    );
    await expect(fetchContactHovercard(7, fetcher, 2000)).resolves.toEqual({
      data: {},
    });
    expect(fetcher).toHaveBeenCalledTimes(2);
  });
});
