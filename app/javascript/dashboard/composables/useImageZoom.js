import { ref, computed } from 'vue';
import {
  debounce,
  calculateCenterOffset,
  applyRotationTransform,
  normalizeToPercentage,
} from '@chatwoot/utils';

// Composable for images in gallery view
export const useImageZoom = imageRef => {
  const MAX_ZOOM_LEVEL = 5;
  const MIN_ZOOM_LEVEL = 1;
  const ZOOM_INCREMENT = 0.2;
  const MOUSE_MOVE_DEBOUNCE_MS = 100;
  const MOUSE_LEAVE_DEBOUNCE_MS = 110;
  const DEFAULT_IMG_TRANSFORM_ORIGIN = 'center center';

  const zoomScale = ref(1);
  const panX = ref(0);
  const panY = ref(0);
  const pointers = new Map();
  let pinchStart = null;
  let dragStart = null;
  const imgTransformOriginPoint = ref(DEFAULT_IMG_TRANSFORM_ORIGIN);
  const activeImageRotation = ref(0);

  const imageWrapperStyle = computed(() => ({
    transform: `rotate(${activeImageRotation.value}deg)`,
  }));

  const imageStyle = computed(() => ({
    transform: `translate(${panX.value}px, ${panY.value}px) scale(${zoomScale.value})`,
    cursor: zoomScale.value > MIN_ZOOM_LEVEL ? 'grab' : 'zoom-in',
    transformOrigin: `${imgTransformOriginPoint.value}`,
  }));

  // Resets the transform origin to center
  const resetTransformOrigin = () => {
    if (imageRef.value) {
      imgTransformOriginPoint.value = DEFAULT_IMG_TRANSFORM_ORIGIN;
    }
  };

  const clampPan = () => {
    const el = imageRef.value;
    if (!el || zoomScale.value <= MIN_ZOOM_LEVEL) {
      panX.value = 0;
      panY.value = 0;
      return;
    }
    const w = el.offsetWidth || el.getBoundingClientRect?.().width || 0;
    const h = el.offsetHeight || el.getBoundingClientRect?.().height || 0;
    const maxX = (w * (zoomScale.value - 1)) / 2 + 48;
    const maxY = (h * (zoomScale.value - 1)) / 2 + 48;
    panX.value = Math.max(-maxX, Math.min(maxX, panX.value));
    panY.value = Math.max(-maxY, Math.min(maxY, panY.value));
  };

  const setScale = scale => {
    zoomScale.value = Math.max(
      MIN_ZOOM_LEVEL,
      Math.min(MAX_ZOOM_LEVEL, scale)
    );
    imgTransformOriginPoint.value = DEFAULT_IMG_TRANSFORM_ORIGIN;
    clampPan();
  };

  // Rotates the current image
  const onRotate = type => {
    if (!imageRef.value) return;
    resetTransformOrigin();

    const rotation = type === 'clockwise' ? 90 : -90;

    // ensure that the value of the rotation is within the range of -360 to 360 degrees
    activeImageRotation.value = (activeImageRotation.value + rotation) % 360;

    // Reset zoom when rotating
    zoomScale.value = 1;
    panX.value = 0;
    panY.value = 0;
    resetTransformOrigin();
  };

  /**
   * Calculates the appropriate transform origin point based on mouse position and image rotation
   * Used to create a natural zoom behavior where the image zooms toward/from the cursor position
   *
   * @param {number} x - The client X coordinate of the mouse pointer
   * @param {number} y - The client Y coordinate of the mouse pointer
   * @returns {{x: number, y: number}} Object containing the transform origin coordinates as percentages
   */
  const getZoomOrigin = (x, y) => {
    // Default to center
    if (!imageRef.value) return { x: 50, y: 50 };

    const rect = imageRef.value.getBoundingClientRect();

    // Step 1: Calculate offset from center
    const { relativeX, relativeY } = calculateCenterOffset(x, y, rect);

    // Step 2: Apply rotation transformation
    const { rotatedX, rotatedY } = applyRotationTransform(
      relativeX,
      relativeY,
      activeImageRotation.value
    );

    // Step 3: Convert to percentage coordinates
    return normalizeToPercentage(rotatedX, rotatedY, rect.width, rect.height);
  };

  // Handles zooming the image
  const onZoom = (scale, x, y) => {
    if (!imageRef.value) return;

    // Calculate new scale within bounds
    const newScale = Math.max(
      MIN_ZOOM_LEVEL,
      Math.min(MAX_ZOOM_LEVEL, zoomScale.value + scale)
    );

    // Skip if no change
    if (newScale === zoomScale.value) return;

    if (x != null && y != null && zoomScale.value === MIN_ZOOM_LEVEL) {
      const rect = imageRef.value.getBoundingClientRect();
      panX.value = (rect.left + rect.width / 2 - x) * (newScale - 1);
      panY.value = (rect.top + rect.height / 2 - y) * (newScale - 1);
    }
    setScale(newScale);
  };

  // Handles double-click zoom toggling
  const onDoubleClickZoomImage = e => {
    if (!imageRef.value) return;
    e.preventDefault();

    const newScale = zoomScale.value > MIN_ZOOM_LEVEL ? MIN_ZOOM_LEVEL : 2.5;
    if (newScale > MIN_ZOOM_LEVEL) {
      const rect = imageRef.value.getBoundingClientRect();
      panX.value = (rect.left + rect.width / 2 - e.clientX) * (newScale - 1);
      panY.value = (rect.top + rect.height / 2 - e.clientY) * (newScale - 1);
    }
    setScale(newScale);
  };

  // Handles mouse wheel zooming for images
  const onWheelImageZoom = e => {
    if (!imageRef.value) return;
    e.preventDefault();

    // Ctrl/Cmd + rolagem (ou pinça do trackpad) = zoom.
    // Rolagem comum com zoom aplicado = rolar/arrastar a imagem.
    if (!e.ctrlKey && !e.metaKey && zoomScale.value > MIN_ZOOM_LEVEL) {
      panX.value -= e.deltaX || 0;
      panY.value -= e.deltaY || 0;
      clampPan();
      return;
    }
    const scale = e.deltaY > 0 ? -ZOOM_INCREMENT : ZOOM_INCREMENT;
    onZoom(scale, e.clientX, e.clientY);
  };

  /**
   * Sets transform origin to mouse position during hover.
   * Enables precise scroll/double-click zoom targeting by updating the
   * transform origin to cursor position. Only active at minimum zoom level.
   * Debounced (100ms) to improve performance during rapid mouse movement.
   */
  const onMouseMove = debounce(
    e => {
      if (!imageRef.value) return;
      if (zoomScale.value !== MIN_ZOOM_LEVEL) return;

      const { x: originX, y: originY } = getZoomOrigin(e.clientX, e.clientY);
      imgTransformOriginPoint.value = `${originX}% ${originY}%`;
    },
    MOUSE_MOVE_DEBOUNCE_MS,
    false
  );

  /**
   * Resets transform origin to center when mouse leaves image.
   * Ensures button-based zooming works predictably after hover ends.
   * Uses slightly longer debounce (110ms) to avoid conflicts with onMouseMove.
   */
  const onMouseLeave = debounce(
    () => {
      if (!imageRef.value) return;
      if (zoomScale.value !== MIN_ZOOM_LEVEL) return;
      imgTransformOriginPoint.value = DEFAULT_IMG_TRANSFORM_ORIGIN;
    },
    MOUSE_LEAVE_DEBOUNCE_MS,
    false
  );

  // Arrastar com mouse/dedo e zoom de pinça (dois dedos)
  const onPointerDown = e => {
    pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
    e.currentTarget?.setPointerCapture?.(e.pointerId);
    if (pointers.size === 2) {
      const [a, b] = [...pointers.values()];
      pinchStart = {
        distance: Math.hypot(a.x - b.x, a.y - b.y) || 1,
        scale: zoomScale.value,
        panX: panX.value,
        panY: panY.value,
        midX: (a.x + b.x) / 2,
        midY: (a.y + b.y) / 2,
      };
      dragStart = null;
    } else if (pointers.size === 1) {
      dragStart = { x: e.clientX, y: e.clientY, panX: panX.value, panY: panY.value };
    }
  };

  const onPointerMove = e => {
    if (!pointers.has(e.pointerId)) return;
    pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
    if (pointers.size === 2 && pinchStart) {
      e.preventDefault();
      const [a, b] = [...pointers.values()];
      const distance = Math.hypot(a.x - b.x, a.y - b.y) || 1;
      panX.value = pinchStart.panX + (a.x + b.x) / 2 - pinchStart.midX;
      panY.value = pinchStart.panY + (a.y + b.y) / 2 - pinchStart.midY;
      setScale(pinchStart.scale * (distance / pinchStart.distance));
    } else if (pointers.size === 1 && dragStart && zoomScale.value > MIN_ZOOM_LEVEL) {
      e.preventDefault();
      panX.value = dragStart.panX + e.clientX - dragStart.x;
      panY.value = dragStart.panY + e.clientY - dragStart.y;
      clampPan();
    }
  };

  const onPointerUp = e => {
    pointers.delete(e.pointerId);
    if (pointers.size < 2) pinchStart = null;
    if (pointers.size === 1) {
      const [only] = [...pointers.values()];
      dragStart = { x: only.x, y: only.y, panX: panX.value, panY: panY.value };
    } else if (pointers.size === 0) {
      dragStart = null;
    }
  };

  const resetZoomAndRotation = () => {
    activeImageRotation.value = 0;
    zoomScale.value = 1;
    panX.value = 0;
    panY.value = 0;
    pointers.clear();
    pinchStart = null;
    dragStart = null;
    resetTransformOrigin();
  };

  return {
    zoomScale,
    imgTransformOriginPoint,
    activeImageRotation,
    imageWrapperStyle,
    imageStyle,
    getZoomOrigin,
    resetTransformOrigin,
    onRotate,
    onZoom,
    onDoubleClickZoomImage,
    onWheelImageZoom,
    onMouseMove,
    onMouseLeave,
    onPointerDown,
    onPointerMove,
    onPointerUp,
    panX,
    panY,
    resetZoomAndRotation,
  };
};
