// Texto legível sobre uma cor qualquer (coluna personalizada,
// etiqueta): a cor vem do dado e pode ser clara ou escura, então a
// letra não pode ser fixa branca nem preta. Escolhe preto ou branco
// pelo maior contraste WCAG contra o fundo real.
const parseColor = color => {
  if (!color || typeof color !== 'string') return null;
  const value = color.trim();
  const hex = value.match(/^#([0-9a-f]{3}|[0-9a-f]{6})$/i);
  if (hex) {
    const digits =
      hex[1].length === 3
        ? hex[1].split('').map(digit => digit + digit).join('')
        : hex[1];
    return [0, 2, 4].map(index =>
      parseInt(digits.slice(index, index + 2), 16)
    );
  }
  const rgb = value.match(/^rgba?\(\s*(\d+)[,\s]+(\d+)[,\s]+(\d+)/i);
  if (rgb) return [Number(rgb[1]), Number(rgb[2]), Number(rgb[3])];
  return null;
};

const luminance = ([red, green, blue]) => {
  const channel = value => {
    const ratio = value / 255;
    return ratio <= 0.03928
      ? ratio / 12.92
      : ((ratio + 0.055) / 1.055) ** 2.4;
  };
  return (
    0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
  );
};

export const readableTextColor = background => {
  const rgb = parseColor(background);
  if (!rgb) return '#ffffff';
  const backgroundLuminance = luminance(rgb);
  const contrastWithWhite = 1.05 / (backgroundLuminance + 0.05);
  const contrastWithBlack = (backgroundLuminance + 0.05) / 0.05;
  return contrastWithBlack >= contrastWithWhite ? '#111827' : '#ffffff';
};
