// Agrega os dados horários (timestamp + value) em barras por dia, com
// total, média diária e pico de horário — números legíveis, sem quadradinhos.
export const aggregateByDay = (data = []) => {
  const byDay = new Map();
  const byHour = new Map();
  let total = 0;

  data.forEach(item => {
    const value = item?.value || 0;
    if (!item?.timestamp) return;
    const date = new Date(item.timestamp * 1000);
    const dayKey = `${date.getFullYear()}-${date.getMonth()}-${date.getDate()}`;
    const existing = byDay.get(dayKey) || {
      dayKey,
      date: new Date(date.getFullYear(), date.getMonth(), date.getDate()),
      total: 0,
    };
    existing.total += value;
    byDay.set(dayKey, existing);
    byHour.set(date.getHours(), (byHour.get(date.getHours()) || 0) + value);
    total += value;
  });

  const days = [...byDay.values()].sort((a, b) => a.date - b.date);
  const maxDayTotal = Math.max(1, ...days.map(day => day.total));
  const peakDay = days.reduce(
    (peak, day) => (!peak || day.total > peak.total ? day : peak),
    null
  );
  const peakHourEntry = [...byHour.entries()].reduce(
    (peak, entry) => (!peak || entry[1] > peak[1] ? entry : peak),
    null
  );

  return {
    days: days.map(day => ({
      ...day,
      widthPercent: Math.max(day.total ? 4 : 0, (day.total / maxDayTotal) * 100),
    })),
    total,
    dailyAverage: days.length ? total / days.length : 0,
    peakDay,
    peakHour: peakHourEntry
      ? { hour: peakHourEntry[0], total: peakHourEntry[1] }
      : null,
  };
};
