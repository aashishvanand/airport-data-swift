#!/usr/bin/env node
// Generate Sources/AirportData/ToolSchemas.swift from `airportTools` in airport-data-js,
// so tool names and schemas stay the same in both libraries.
//
//     node scripts/generate_tool_schemas.mjs [branch, tag or commit]    (default: main)
//
// The definitions are read from GitHub, not from a local checkout that may be out of date, and
// the exact commit is noted in the output. They are TypeScript, so reading them means running
// them: that happens in a separate process without environment variables, file access beyond the
// one module, child processes or network access.
//
// Needs Node 25 or later, whose permission model covers the network.
import { execFileSync } from 'node:child_process';
import { mkdtempSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const REPO = 'aashishvanand/airport-data-js';
// Functions this library does not have yet. Remove a name once it is ported.
const NOT_PORTED = new Set(['getAirportByFaaCode', 'getAirportByAnyCode', 'distanceAndBearing', 'convertAirportTime']);
// Claims that only hold for airport-data-js.
const JS_ONLY = [' City and airport names in other scripts also work (e.g., "東京", "Москва").',
    " Pass date/locale/dateStyle/timeStyle as the second (options) argument."];

if (Number(process.versions.node.split('.')[0]) < 25) throw new Error('Needs Node 25 or later');

async function download(url, accept) {
    const response = await fetch(url, { headers: { accept, 'user-agent': 'generate-tool-schemas' } });
    if (!response.ok) throw new Error(`${url}: HTTP ${response.status}`);
    return (await response.text()).trim();
}

const ref = process.argv[2] ?? 'main';
const commit = await download(
    `https://api.github.com/repos/${REPO}/commits/${encodeURIComponent(ref)}`, 'application/vnd.github.sha');
if (!/^[0-9a-f]{40}$/.test(commit)) throw new Error(`Not a commit: ${commit.slice(0, 80)}`);
const source = await download(`https://raw.githubusercontent.com/${REPO}/${commit}/src/tools.ts`, 'text/plain');

const dir = realpathSync(mkdtempSync(join(tmpdir(), 'airport-tools-')));
let tools;
try {
    const module = join(dir, 'tools.mts');
    writeFileSync(module, source);
    const print = `import { airportTools } from ${JSON.stringify(pathToFileURL(module).href)};
        process.stdout.write(JSON.stringify(airportTools));`;
    tools = JSON.parse(execFileSync(
        process.execPath,
        ['--permission', `--allow-fs-read=${dir}`, '--input-type=module', '--eval', print],
        { cwd: dir, env: {}, encoding: 'utf8', timeout: 30_000, maxBuffer: 16 * 1024 * 1024 },
    ));
} finally {
    rmSync(dir, { recursive: true });
}

const kept = tools.filter(tool => !NOT_PORTED.has(tool.name)).map(tool => ({
    ...tool,
    description: JS_ONLY.reduce((text, claim) => text.replace(claim, ''), tool.description),
}));
const json = JSON.stringify(kept, null, 2);
// Either would end the raw string below or run upstream text as Swift code (`\#(...)`).
if (json.includes('"""#') || json.includes('\\#')) throw new Error('A schema contains a Swift string delimiter or escape');

const target = join(dirname(fileURLToPath(import.meta.url)), '../Sources/AirportData/ToolSchemas.swift');
writeFileSync(target, `// Generated from ${REPO} by scripts/generate_tool_schemas.mjs. Do not edit by hand.
// Source commit: ${commit}
// swift-format-ignore-file

let toolSchemasJSON = #"""
${json}
"""#
`);
console.log(`Wrote ${kept.length} tools from ${commit.slice(0, 12)}; left out ${[...NOT_PORTED].join(', ')}`);
