// Parses Mermaid diagrams with Mermaid's own parser. Reads a JSON array of diagrams from standard input, each
// { "source": <its source>, "firstLine": <the line of its document its source starts on, from 1> }, and writes a JSON
// array of verdicts, one for each diagram in order: { "parses": true, "type": <diagram type> }, or
// { "parses": false, "line": <the line of its document the error is on>, "message": <Mermaid's message> }.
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

const diagrams = JSON.parse(Buffer.concat(chunks).toString('utf8'));
if (
  !Array.isArray(diagrams) ||
  diagrams.some((diagram) => typeof diagram?.source !== 'string' || !Number.isInteger(diagram?.firstLine))
) {
  throw new Error('Standard input must hold a JSON array of diagrams, each with its source and its first line.');
}

// What Mermaid 11.17.2 removes from a diagram's source before it parses it, in order: the carriage return of each line
// ending, its front matter, its directives, its comment lines, and the whitespace that then leads it. Its rewriting of
// attribute quotes moves no character.
const removals = [
  /\r(?=\n)/g,
  /^([^\S\n\r]*)-{3}\s*[\n\r](.*?)[\n\r]\1-{3}\s*[\n\r]+/gs,
  /%{2}{\s*(?:(\w+)\s*:|(\w+))\s*(?:(\w+)|((?:(?!}%{2}).|\r?\n)*))?\s*(?:}%{2})?/gi,
  /^\s*%%(?!{)[^\n]+\n?/gm,
  /^\s+/g,
];

// The text Mermaid parses from a diagram's source, with the offset each of its characters has in the source.
function parsedText(source) {
  let text = source;
  let offsets = Array.from({ length: source.length }, (_, index) => index);

  for (const removal of removals) {
    let keptText = '';
    const keptOffsets = [];
    let from = 0;

    for (const match of text.matchAll(removal)) {
      keptText += text.slice(from, match.index);
      for (let index = from; index < match.index; index++) {
        keptOffsets.push(offsets[index]);
      }
      from = match.index + match[0].length;
    }

    text = keptText + text.slice(from);
    offsets = keptOffsets.concat(offsets.slice(from));
  }

  return { text, offsets };
}

// The line of its document and the column, both counted from 1, of a line and a column of the text Mermaid parsed
// from a diagram.
function documentPosition(diagram, parsed, line, column) {
  let position = 0;
  for (let at = 1; at < line && position < parsed.text.length; at++) {
    const end = parsed.text.indexOf('\n', position);
    position = end < 0 ? parsed.text.length : end + 1;
  }

  position = Math.min(position + column - 1, parsed.text.length);
  const offset = position < parsed.offsets.length ? parsed.offsets[position] : diagram.source.length;
  const before = diagram.source.slice(0, offset);

  return {
    line: diagram.firstLine + before.split('\n').length - 1,
    column: offset - before.lastIndexOf('\n'),
  };
}

// The line an error names, within the text Mermaid parsed: the location an older parser gives, or the first "line N" a
// newer one writes, or else the text's first line, where the diagram's type is declared.
function errorLine(error) {
  const located = error?.hash?.loc?.first_line;
  if (Number.isInteger(located)) {
    return located;
  }

  const written = /\bline (\d+)/.exec(error?.message ?? '');
  return written ? Number(written[1]) : 1;
}

// Mermaid's message on one line, each position it names given in the document. An older parser quotes the source and
// points at the error under it, then says what it expected; the quote and the pointer are left out, since the line
// number names the place. A newer one names each error's line and column, and its offset, which counts in the text
// Mermaid parsed alone, and is left out.
function errorMessage(error, diagram, parsed) {
  const lines = String(error?.message ?? error).split(/\r?\n/);
  const pointer = lines.findIndex((line) => /^-*\^$/.test(line.trim()));
  const kept = pointer >= 0 ? lines.slice(pointer + 1) : lines;

  return kept
    .map((line) => line.trim())
    .filter(Boolean)
    .join(' ')
    .replace(/\bon line (\d+), column (\d+)/g, (_, line, column) => {
      const position = documentPosition(diagram, parsed, Number(line), Number(column));
      return `on line ${position.line}, column ${position.column}`;
    })
    .replace(/ at offset: \d+/g, '');
}

const verdicts = [];
for (const diagram of diagrams) {
  try {
    const result = await mermaid.parse(diagram.source);
    verdicts.push({ parses: true, type: result.diagramType });
  } catch (error) {
    const parsed = parsedText(diagram.source);
    verdicts.push({
      parses: false,
      line: documentPosition(diagram, parsed, errorLine(error), 1).line,
      message: errorMessage(error, diagram, parsed),
    });
  }
}

process.stdout.write(JSON.stringify(verdicts));
