import { readableTextColor } from '../contrastText';

describe('readableTextColor', () => {
  it('fundo claro recebe letra escura', () => {
    expect(readableTextColor('#ffffff')).toBe('#111827');
    expect(readableTextColor('#fde68a')).toBe('#111827');
    expect(readableTextColor('#fff')).toBe('#111827');
  });

  it('fundo escuro recebe letra branca', () => {
    expect(readableTextColor('#111827')).toBe('#ffffff');
    expect(readableTextColor('#6e56cf')).toBe('#ffffff');
    expect(readableTextColor('rgb(30, 41, 59)')).toBe('#ffffff');
  });

  it('cor inválida ou vazia cai no branco', () => {
    expect(readableTextColor(null)).toBe('#ffffff');
    expect(readableTextColor('')).toBe('#ffffff');
    expect(readableTextColor('roxo')).toBe('#ffffff');
  });
});
