import { aggregateByDay } from '../barChartData';

const ts = (day, hour) => new Date(2026, 11, day, hour).getTime() / 1000;

describe('aggregateByDay', () => {
  it('soma por dia, calcula total, média e pico de horário', () => {
    const result = aggregateByDay([
      { timestamp: ts(14, 9), value: 3 },
      { timestamp: ts(14, 10), value: 2 },
      { timestamp: ts(15, 9), value: 10 },
      { timestamp: ts(15, 11), value: 0 },
    ]);

    expect(result.days.map(day => day.total)).toEqual([5, 10]);
    expect(result.days[1].widthPercent).toBe(100);
    expect(result.days[0].widthPercent).toBe(50);
    expect(result.total).toBe(15);
    expect(result.dailyAverage).toBe(7.5);
    expect(result.peakHour).toEqual({ hour: 9, total: 13 });
  });

  it('retorna vazio sem dados', () => {
    const result = aggregateByDay([]);
    expect(result.days).toEqual([]);
    expect(result.total).toBe(0);
    expect(result.peakHour).toBeNull();
  });
});
