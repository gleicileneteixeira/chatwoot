// Bolinha com número sobre o favicon (estilo WhatsApp Web) e bolinha no
// ícone do atalho/PWA. A contagem é a de conversas abertas não lidas da
// barra lateral (conversationUnreadCounts), não a do sino de notificações.
//
// O desenho é feito sobre o favicon atual da página (href lido na hora),
// sem fixar caminho: assim acompanha logo/favicon personalizado da
// instalação em vez de brigar com ele. O href original de cada <link> fica
// guardado para restaurar quando a contagem zera; se outro código trocar o
// href por um favicon novo, ele passa a ser o novo original.

let lastCount = 0;
let drawToken = 0;

const faviconLinks = () => [...document.querySelectorAll('.favicon')];

const originalHref = link => {
  const { href } = link;
  if (href && !href.startsWith('data:')) {
    link.dataset.originalHref = href;
  }
  return link.dataset.originalHref || href;
};

const restoreFavicons = () => {
  faviconLinks().forEach(link => {
    const original = originalHref(link);
    if (original) link.href = original;
  });
};

const badgeLabel = count => (count > 99 ? '99+' : String(count));

const drawBadge = (image, count) => {
  const size = 64;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const context = canvas.getContext('2d');
  if (!context) return null;

  // Logo um pouco menor e encostado embaixo, à esquerda: sobra o cantinho
  // de cima para a bolinha ficar ao lado do ícone, sem tampar o logo.
  const iconSize = 48;
  context.drawImage(image, 0, size - iconSize, iconSize, iconSize);

  const label = badgeLabel(count);
  // Bolinha como já era, só maior para ficar visível dentro do
  // favicon, no canto superior direito sem tampar o centro do logo,
  // com o número branco dentro em negrito bem grande.
  // Margem de 1px para a borda branca não cortar nas bordas do canvas.
  const pillHeight = 38;
  const pillWidth = label.length > 2 ? 60 : label.length > 1 ? 50 : 38;
  const x = size - pillWidth - 1;
  const y = 1;
  const radius = pillHeight / 2;

  context.beginPath();
  context.moveTo(x + radius, y);
  context.lineTo(x + pillWidth - radius, y);
  context.arc(
    x + pillWidth - radius,
    y + radius,
    radius,
    -Math.PI / 2,
    Math.PI / 2
  );
  context.lineTo(x + radius, y + pillHeight);
  context.arc(x + radius, y + radius, radius, Math.PI / 2, Math.PI * 1.5);
  context.closePath();
  context.fillStyle = '#e02424';
  context.fill();
  context.lineWidth = 3;
  context.strokeStyle = '#ffffff';
  context.stroke();

  context.fillStyle = '#ffffff';
  context.font = `bold ${label.length > 2 ? 21 : label.length > 1 ? 24 : 26}px sans-serif`;
  context.textAlign = 'center';
  context.textBaseline = 'middle';
  context.fillText(label, x + pillWidth / 2, y + pillHeight / 2 + 1);

  return canvas.toDataURL('image/png');
};

export const setFaviconBadge = count => {
  const value = Math.max(0, Number(count) || 0);
  lastCount = value;
  drawToken += 1;
  const token = drawToken;

  const links = faviconLinks();
  if (!links.length) return;

  if (value === 0) {
    restoreFavicons();
    return;
  }

  const source = originalHref(links[0]);
  if (!source) return;

  const image = new Image();
  image.onload = () => {
    // Uma contagem mais nova já desenhou por cima: ignora este desenho.
    if (token !== drawToken) return;
    const dataUrl = drawBadge(image, value);
    if (!dataUrl) return;
    links.forEach(link => {
      link.href = dataUrl;
    });
  };
  image.onerror = () => {
    // Favicon inacessível (ex.: logo externa sem CORS): mantém o favicon
    // como está em vez de quebrar a aba.
  };
  image.src = source;
};

// Compatível com o alerta sonoro: sem contagem, reaproveita a última
// conhecida (ou 1, porque o alerta só toca quando há conversa esperando).
export const showBadgeOnFavicon = count => {
  setFaviconBadge(count ?? (lastCount || 1));
};

// Bolinha no ícone do app instalado (PWA). iOS 16.4+ e Chromium suportam;
// no Android quem decide é o launcher do aparelho. Limpa quando zera.
export const setAppBadgeCount = count => {
  if (!('setAppBadge' in navigator)) return;
  const value = Math.max(0, Number(count) || 0);
  const action =
    value > 0 ? navigator.setAppBadge(value) : navigator.clearAppBadge();
  if (action && action.catch) action.catch(() => {});
};

// Título da aba igual ao WhatsApp: "(12) Nome" quando há não lidas,
// sem o número quando zera. O título base é o atual sem o prefixo.
const updateTabTitle = count => {
  const base = document.title.replace(/^\(\d+\+?\)\s*/, '');
  document.title = count > 0 ? `(${badgeLabel(count)}) ${base}` : base;
};

export const updateNotificationBadges = count => {
  // Contagem ainda desconhecida (app acabou de abrir): não mexe na
  // bolinha. Só o número real do servidor atualiza — abrir o app não
  // zera; abrir a conversa é que baixa a contagem daquela.
  if (count === null || count === undefined) return;
  setFaviconBadge(count);
  setAppBadgeCount(count);
  updateTabTitle(Math.max(0, Number(count) || 0));
};

// Base do favicon vinda da config da instalação (frente de marca): o href
// original guardado de cada link, sem caminho fixo.
export const originalFaviconHref = link =>
  link.dataset.originalHref || link.getAttribute('href');

// Compatível com o alerta sonoro antigo: ao voltar para a aba sem contagem
// pendente, restaura o favicon original.
export const initFaviconSwitcher = () => {
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible' && lastCount === 0) {
      restoreFavicons();
    }
  });
};
