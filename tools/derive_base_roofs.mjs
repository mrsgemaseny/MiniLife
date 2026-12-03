import { readFileSync, writeFileSync } from 'node:fs';

const root = new URL('../data/base_tiles/', import.meta.url);
const manifest = JSON.parse(readFileSync(new URL('manifest.json', root), 'utf8'));
const floorTokens = new Set(['wood_floor', 'stone_floor']);
const wallTokens = new Set(['brick', 'pillar', 'stone_wall', 'wood_wall', 'door']);
const key = (x, y) => `${x},${y}`;
const directions = [[1, 0], [-1, 0], [0, 1], [0, -1]];

function tilesFor(entry) {
  const bytes = readFileSync(new URL(entry.packed_file, root));
  const tiles = new Map();
  for (const [chunkKey, [offset, count]] of Object.entries(entry.chunks)) {
    const [cx, cy] = chunkKey.split(',').map(Number);
    if (offset < 0 || offset + count * 3 > bytes.length) throw new Error(`Invalid chunk span: ${entry.source} ${chunkKey}`);
    for (let index = 0; index < count; index++) {
      const at = offset + index * 3;
      const x = cx * 16 + bytes[at];
      const y = cy * 16 + bytes[at + 1];
      const token = manifest.tokens[bytes[at + 2]];
      if (!token) throw new Error(`Invalid token: ${entry.source} ${chunkKey}`);
      tiles.set(key(x, y), token);
    }
  }
  if (tiles.size !== entry.block_count) throw new Error(`Block count mismatch: ${entry.source}`);
  return tiles;
}

function candidateRooms(tiles) {
  const visited = new Set();
  const rooms = [];
  for (const [start, token] of tiles) {
    if (!floorTokens.has(token) || visited.has(start)) continue;
    const queue = [start];
    visited.add(start);
    let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
    let coveredEdges = 0, totalEdges = 0;
    const entrances = new Set();
    for (let index = 0; index < queue.length; index++) {
      const [x, y] = queue[index].split(',').map(Number);
      minX = Math.min(minX, x); minY = Math.min(minY, y);
      maxX = Math.max(maxX, x); maxY = Math.max(maxY, y);
      for (const [dx, dy] of directions) {
        const next = key(x + dx, y + dy);
        const neighbor = tiles.get(next);
        if (neighbor === token) {
          if (!visited.has(next)) { visited.add(next); queue.push(next); }
        } else {
          totalEdges++;
          if (wallTokens.has(neighbor)) coveredEdges++;
          if (neighbor === 'door') entrances.add(next);
        }
      }
    }
    const width = maxX - minX + 1;
    const height = maxY - minY + 1;
    const fill = queue.length / (width * height);
    const enclosure = totalEdges ? coveredEdges / totalEdges : 0;
    if (width >= 3 && height >= 3 && queue.length >= 9 && fill >= 0.9 && enclosure >= 0.7) {
      rooms.push({ x: minX, y: minY, width, height, floor: token,
        entrances: [...entrances].map(point => point.split(',').map(Number)),
        fill: +fill.toFixed(3), enclosure: +enclosure.toFixed(3) });
    }
  }
  return rooms;
}

const templates = manifest.templates.map(entry => ({ source: entry.source, block_count: entry.block_count, rooms: candidateRooms(tilesFor(entry)) }));
const output = { schema_version: 1, source_manifest: 'data/base_tiles/manifest.json', templates };
const outputPath = new URL('../data/base_tiles/roofs.json', import.meta.url);
const serialized = JSON.stringify(output, null, 2) + '\n';
if (process.argv.includes('--check')) {
  if (readFileSync(outputPath, 'utf8') !== serialized) throw new Error('Roof metadata is stale; regenerate with node tools/derive_base_roofs.mjs');
} else {
  writeFileSync(outputPath, serialized);
}
for (const entry of templates) console.log(`${entry.source}: ${entry.rooms.length} enclosed floors`);
console.log(`Total candidates: ${templates.reduce((sum, entry) => sum + entry.rooms.length, 0)}; report: ${outputPath.pathname}`);
