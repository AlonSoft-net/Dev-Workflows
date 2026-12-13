// Parses Mermaid diagrams with Mermaid's own parser. Reads a JSON array of diagram sources from standard input, and
// writes a JSON array of verdicts, one for each source in order: { "parses": true, "type": <diagram type> }, or
// { "parses": false, "line": <line of the error within the source, from 1>, "message": <Mermaid's message> }.
import { JSDOM } from 'jsdom';

// Mermaid reads a browser's window and document as it loads, and parses without drawing anything into them.
const dom = new JSDOM('<!DOCTYPE html><body></body>');
globalThis.window = dom.window;
globalThis.document = dom.window.document;
globalThis.DOMPurify = (await import('dompurify')).default(dom.window);

const mermaid = (await import('mermaid')).default;
mermaid.initialize({ startOnLoad: false });

const chunks = [];
for await (const chunk of process.stdin) {
  chunks.push(chunk);
}

const sources = JSON.parse(Buffer.concat(chunks).toString('utf8'));
if (!Array.isArray(sources) || sources.some((source) => typeof source !== 'string')) {
  throw new Error('Standard input must hold a JSON array of diagram sources.');
}

// The line an error names: the location an older parser gives, or the first "line N" a newer one writes, or else the
// diagram's first line, where its type is declared.
function errorLine(error) {
  const located = error?.hash?.loc?.first_line;
  if (Number.isInteger(located)) {
    return located;
  }

  const written = /\bline (\d+)/.exec(error?.message ?? '');
  return written ? Number(written[1]) : 1;
}

// Mermaid's message on one line. An older parser quotes the source and points at the error under it, then says what
// it expected; the quote and the pointer are left out, since the line number names the place.
function errorMessage(error) {
  const lines = String(error?.message ?? error).split(/\r?\n/);
  const pointer = lines.findIndex((line) => /^-*\^$/.test(line.trim()));
  const kept = pointer >= 0 ? lines.slice(pointer + 1) : lines;
  return kept.map((line) => line.trim()).filter(Boolean).join(' ');
}

const verdicts = [];
for (const source of sources) {
  try {
    const result = await mermaid.parse(source);
    verdicts.push({ parses: true, type: result.diagramType });
  } catch (error) {
    verdicts.push({ parses: false, line: errorLine(error), message: errorMessage(error) });
  }
}

process.stdout.write(JSON.stringify(verdicts));
