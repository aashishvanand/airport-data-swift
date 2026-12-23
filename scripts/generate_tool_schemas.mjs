#!/usr/bin/env node
// Generate Sources/AirportData/ToolSchemas.swift from `airportTools` in airport-data-js,
// so tool names and schemas stay the same in both libraries.
//
//     node scripts/generate_tool_schemas.mjs ../airport-data-js
//
// Needs Node 22.18 or later, which can import TypeScript.
import { copyFileSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const source = process.argv[2];
if (!source) {
    console.error('Usage: node scripts/generate_tool_schemas.mjs <path to airport-data-js>');
    process.exit(1);
}

// Functions this library does not have yet. Remove a name once it is ported.
const NOT_PORTED = new Set(['getAirportByFaaCode', 'getAirportByAnyCode', 'distanceAndBearing', 'convertAirportTime']);
// Claims that only hold for airport-data-js.
const JS_ONLY = [' City and airport names in other scripts also work (e.g., "東京", "Москва").',
    " Pass date/locale/dateStyle/timeStyle as the second (options) argument."];

// Imported from a copy named .mts, because the JS package is not marked as ES modules.
const dir = mkdtempSync(join(tmpdir(), 'airport-tools-'));
let tools;
try {
    copyFileSync(join(source, 'src/tools.ts'), join(dir, 'tools.mts'));
    ({ airportTools: tools } = await import(pathToFileURL(join(dir, 'tools.mts')).href));
} finally {
    rmSync(dir, { recursive: true });
}

const kept = tools.filter(tool => !NOT_PORTED.has(tool.name)).map(tool => ({
    ...tool,
    description: JS_ONLY.reduce((text, claim) => text.replace(claim, ''), tool.description),
}));
const json = JSON.stringify(kept, null, 2);
if (json.includes('"""#')) throw new Error('A schema contains the Swift string delimiter');

const target = join(dirname(fileURLToPath(import.meta.url)), '../Sources/AirportData/ToolSchemas.swift');
writeFileSync(target, `// Generated from airport-data-js by scripts/generate_tool_schemas.mjs. Do not edit by hand.
// swift-format-ignore-file

let toolSchemasJSON = #"""
${json}
"""#
`);
console.log(`Wrote ${kept.length} tools; left out ${[...NOT_PORTED].join(', ')}`);
