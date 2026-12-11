export const MIN_ZOOM = 3;
export const MAX_ZOOM = 12;

export interface MapView {
  zoom: number;
  centerLat: number;
  centerLon: number;
}

export interface MapPoint {
  lat: number;
  lon: number;
}

function clampLon(lon: number): number {
  return Math.min(180, Math.max(-180, lon));
}

function clampLat(lat: number): number {
  return Math.min(90, Math.max(-90, lat));
}

export function clampZoom(zoom: number): number {
  return Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, Math.round(zoom)));
}

export function worldWidth(zoom: number): number {
  return 256 * Math.pow(2, zoom - MIN_ZOOM);
}

/** Convert coordinates into the same equirectangular projection as the bundled SVG. */
export function project(lon: number, lat: number, zoom: number): MapPoint {
  const width = worldWidth(zoom);
  return { lat: (90 - clampLat(lat)) / 360 * width, lon: (clampLon(lon) + 180) / 360 * width };
}

export function unproject(px: number, py: number, zoom: number): MapPoint {
  const width = worldWidth(zoom);
  return { lat: clampLat(90 - py / width * 360), lon: clampLon(px / width * 360 - 180) };
}

/** Convert a tap inside the viewport into a coordinate. */
export function pointAt(view: MapView, width: number, height: number, x: number, y: number): MapPoint {
  const zoom = clampZoom(view.zoom);
  const center = project(view.centerLon, view.centerLat, zoom);
  return unproject(center.lon - width / 2 + x, center.lat - height / 2 + y, zoom);
}

/** Screen position of a coordinate inside the viewport. */
export function screenAt(view: MapView, width: number, height: number, lat: number, lon: number): MapPoint {
  const zoom = clampZoom(view.zoom);
  const center = project(view.centerLon, view.centerLat, zoom);
  const point = project(lon, lat, zoom);
  return { lat: point.lat - (center.lat - height / 2), lon: point.lon - (center.lon - width / 2) };
}

/** Move the map by a pixel delta (drag). */
export function panBy(view: MapView, dx: number, dy: number): MapView {
  const zoom = clampZoom(view.zoom);
  const center = project(view.centerLon, view.centerLat, zoom);
  const moved = unproject(center.lon - dx, center.lat - dy, zoom);
  return { zoom: zoom, centerLat: moved.lat, centerLon: moved.lon };
}
