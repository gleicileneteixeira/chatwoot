import {
  PALETTE_DRAG_TYPE, dedupeStackedSteps, dedupeStepsForSave,
  moveStepByUid, paletteDragType, payloadStepId, zoomAtPoint,
} from '../canvasInteractions';

describe('canvasInteractions', () => {
  it('arrastar atualiza _x/_y do mesmo bloco, sem criar outro', () => {
    const steps = [
      { uid: 's10', id: 10, config: { _x: 100, _y: 50 } },
      { uid: 's11', id: 11, config: { _x: 100, _y: 200 } },
    ];
    const moved = moveStepByUid(steps, 's10', { x: 100, y: 50 }, 40, -20, 2);
    expect(moved).toBe(steps[0]);
    expect(steps).toHaveLength(2);
    expect(steps[0]).toMatchObject({ uid: 's10', id: 10, config: { _x: 120, _y: 40 } });
    expect(steps[1].config).toEqual({ _x: 100, _y: 200 });
  });

  it('salvar manda o id existente para não duplicar no servidor', () => {
    expect(payloadStepId({ uid: 's10', id: 10 })).toBe(10);
    expect(payloadStepId({ uid: 'tmp-1', id: null }, { 'tmp-1': 99 })).toBe(99);
    expect(payloadStepId({ uid: 'tmp-2', id: null })).toBeUndefined();
  });

  it('soltar no quadro só cria bloco vindo da paleta', () => {
    const palette = {
      types: [PALETTE_DRAG_TYPE],
      getData: type => (type === PALETTE_DRAG_TYPE ? 'create_deal' : ''),
    };
    const nodeText = {
      types: ['text/plain'],
      getData: () => 'create_deal',
    };
    expect(paletteDragType(palette)).toBe('create_deal');
    expect(paletteDragType(nodeText)).toBe('');
    expect(paletteDragType(null)).toBe('');
  });

  it('cópia empilhada sobre o original sai ao abrir, igual de propósito fica', () => {
    const config = { pipeline_id: 3, _x: 320, _y: 180 };
    const steps = [
      { uid: 's1', id: 1, block_type: 'start', position: 1, config: { _x: 320, _y: 32 }, nextUid: 's2' },
      { uid: 's2', id: 2, block_type: 'create_deal', position: 2, config: { ...config }, nextUid: 's3' },
      { uid: 's9', id: 9, block_type: 'create_deal', position: 2, config: { ...config }, nextUid: '' },
      { uid: 's3', id: 3, block_type: 'send_text', position: 3, config: { text: 'oi', _x: 320, _y: 328 }, nextUid: 's9' },
      { uid: 's4', id: 4, block_type: 'create_deal', position: 4, config: { ...config, _y: 476 }, nextUid: '' },
    ];
    const { steps: kept, removed } = dedupeStackedSteps(steps);
    expect(kept.map(step => step.uid)).toEqual(['s1', 's2', 's3', 's4']);
    expect(removed.map(step => step.id)).toEqual([9]);
    expect(kept[2].nextUid).toBe('s2');
  });

  it('salvar nunca manda o mesmo bloco duas vezes', () => {
    const steps = [
      { uid: 's2', id: 2 },
      { uid: 's2', id: 2 },
      { uid: 'tmp-1', id: 2 },
      { uid: 'tmp-2', id: null },
    ];
    expect(dedupeStepsForSave(steps).map(step => step.uid)).toEqual(['s2', 'tmp-2']);
  });

  it('Ctrl+scroll aproxima/afasta ancorado no cursor e respeita limites', () => {
    const zoomedIn = zoomAtPoint({
      zoom: 1, pan: { x: 24, y: 24 }, point: { x: 224, y: 124 }, deltaY: -100,
    });
    expect(zoomedIn.zoom).toBeGreaterThan(1);
    expect((224 - zoomedIn.pan.x) / zoomedIn.zoom).toBeCloseTo(200);
    expect((124 - zoomedIn.pan.y) / zoomedIn.zoom).toBeCloseTo(100);

    const zoomedOut = zoomAtPoint({
      zoom: 1, pan: { x: 24, y: 24 }, point: { x: 224, y: 124 }, deltaY: 100,
    });
    expect(zoomedOut.zoom).toBeLessThan(1);
    expect(zoomAtPoint({ zoom: 1.6, pan: { x: 0, y: 0 }, point: { x: 0, y: 0 }, deltaY: -1000 }).zoom).toBe(1.6);
    expect(zoomAtPoint({ zoom: 0.35, pan: { x: 0, y: 0 }, point: { x: 0, y: 0 }, deltaY: 1000 }).zoom).toBe(0.35);
  });
});
