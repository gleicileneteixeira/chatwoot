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

// Só a paleta cria bloco ao soltar no quadro, e ela se identifica
// com este tipo próprio. Arrastar um bloco que já existe (ou texto
// selecionado) nunca traz esse tipo, então o drop do quadro ignora
// e nada nasce cópia conectada no fim do fluxo.
export const PALETTE_DRAG_TYPE = 'application/x-atto-flow-block';

export const paletteDragType = dataTransfer => {
  if (!dataTransfer?.types?.includes(PALETTE_DRAG_TYPE)) return '';
  return dataTransfer.getData(PALETTE_DRAG_TYPE) || '';
};

const stableConfigKey = value => {
  if (Array.isArray(value)) return `[${value.map(stableConfigKey).join(',')}]`;
  if (value && typeof value === 'object') {
    return `{${Object.keys(value).sort()
      .map(key => `${JSON.stringify(key)}:${stableConfigKey(value[key])}`)
      .join(',')}}`;
  }
  return JSON.stringify(value) ?? 'null';
};

// Cópia antiga do salvamento sem id fica empilhada exatamente sobre
// o original: mesmo tipo, mesma posição na ordem e mesma config
// (incluindo _x/_y). Ao abrir o fluxo ela sai da tela e entra na
// fila de exclusão do próximo salvamento — arrastar o bloco só
// move, sem revelar uma cópia escondida embaixo. Bloco igual de
// propósito tem outra posição/lugar e não é tocado.
export const dedupeStackedSteps = steps => {
  const keptByKey = new Map();
  const kept = [];
  const removed = [];
  const remapUid = {};
  steps.forEach(step => {
    const key = [
      step.block_type,
      step.position ?? '',
      stableConfigKey(step.config || {}),
    ].join('|');
    const existing = keptByKey.get(key);
    if (!existing || !step.id || !existing.id) {
      if (!existing) keptByKey.set(key, step);
      kept.push(step);
      return;
    }
    // Fica o que tem ligação manual; sem ligação, o id menor
    // (o original, criado antes da cópia).
    const linked = item => Boolean(item.nextUid || item.trueUid || item.falseUid);
    const winner = linked(existing) === linked(step)
      ? (existing.id < step.id ? existing : step)
      : (linked(existing) ? existing : step);
    const loser = winner === existing ? step : existing;
    if (winner === step) {
      kept[kept.indexOf(existing)] = step;
      keptByKey.set(key, step);
    }
    removed.push(loser);
    remapUid[loser.uid] = winner.uid;
  });
  kept.forEach(step => {
    ['nextUid', 'trueUid', 'falseUid'].forEach(field => {
      if (remapUid[step[field]]) step[field] = remapUid[step[field]];
    });
    (step.config?.cases || []).forEach(flowCase => {
      if (remapUid[flowCase.targetUid]) flowCase.targetUid = remapUid[flowCase.targetUid];
    });
    if (remapUid[step.config?.timeout_next_step_id]) {
      step.config.timeout_next_step_id = remapUid[step.config.timeout_next_step_id];
    }
  });
  return { steps: kept, removed };
};

// Antes de salvar, o mesmo bloco nunca vai duas vezes no payload:
// uid ou id repetido mantém só a primeira ocorrência.
export const dedupeStepsForSave = steps => {
  const seenUids = new Set();
  const seenIds = new Set();
  return steps.filter(step => {
    if (seenUids.has(step.uid)) return false;
    if (step.id && seenIds.has(step.id)) return false;
    seenUids.add(step.uid);
    if (step.id) seenIds.add(step.id);
    return true;
  });
};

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
