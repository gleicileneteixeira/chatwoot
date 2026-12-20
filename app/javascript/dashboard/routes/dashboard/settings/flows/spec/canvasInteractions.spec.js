import { moveStepByUid, payloadStepId, zoomAtPoint } from '../canvasInteractions';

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
