// Interações do quadro do fluxo: arrastar mexe no MESMO bloco
// (mesmo uid/id, só _x/_y mudam) e o zoom da rodinha ancora no
// ponto do cursor, sem criar nem clonar bloco nenhum.
export const MIN_ZOOM = 0.35;
export const MAX_ZOOM = 1.6;

export const moveStepByUid = (steps, uid, origin, dx, dy, zoom) => {
  const step = steps.find(item => item.uid === uid);
  if (!step) return null;
  step.config._x = Math.round(origin.x + dx / zoom);
  step.config._y = Math.round(origin.y + dy / zoom);
  return step;
};

// Bloco que já existe no servidor precisa mandar o id ao salvar;
// sem id o nested attributes cria um bloco novo sobreposto a cada
// salvamento (a duplicação vista ao arrastar e salvar).
export const payloadStepId = (step, uidToId = {}) =>
  uidToId[step.uid] || step.id || undefined;

export const zoomAtPoint = ({ zoom, pan, point, deltaY, deltaMode = 0 }) => {
  const normalizedDelta = deltaY * (deltaMode === 1 ? 16 : deltaMode === 2 ? 400 : 1);
  const nextZoom = Math.max(
    MIN_ZOOM,
    Math.min(MAX_ZOOM, zoom * Math.exp(-normalizedDelta * 0.0015))
  );
  const ratio = nextZoom / zoom;
  return {
    zoom: nextZoom,
    pan: {
      x: point.x - (point.x - pan.x) * ratio,
      y: point.y - (point.y - pan.y) * ratio,
    },
  };
};
