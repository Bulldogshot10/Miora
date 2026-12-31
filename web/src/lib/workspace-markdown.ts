// Adapted from Pairspace's MIT-licensed Markdown document converter.
type Node = {
  type: string;
  text?: string;
  attrs?: Record<string, unknown>;
  marks?: Array<{ type: string; attrs?: Record<string, unknown> }>;
  content?: Node[];
};
type Document = { type: "doc"; content: Node[] };

const INLINE_DELIMITERS: Array<[string, string]> = [
  ["**", "bold"],
  ["__", "bold"],
  ["~~", "strike"],
  ["`", "code"],
  ["*", "italic"],
  ["_", "italic"],
];

function textNode(text: string, marks?: Node["marks"]): Node | null {
  return text ? { type: "text", text, ...(marks?.length ? { marks } : {}) } : null;
}
function applyMark(nodes: Node[], mark: { type: string; attrs?: Record<string, unknown> }): Node[] {
  return nodes.map(node => {
    if (node.type === "text") return { ...node, marks: [...(node.marks || []), mark] };
    if (node.content) return { ...node, content: applyMark(node.content, mark) };
    return node;
  });
}

function parseInline(source: string): Node[] {
  const nodes: Node[] = [];
  let plain = "";
  let index = 0;
  const flush = () => {
    const node = textNode(plain);
    if (node) nodes.push(node);
    plain = "";
  };
  while (index < source.length) {
    if (source[index] === "\\" && index + 1 < source.length) {
      plain += source[index + 1];
      index += 2;
      continue;
    }
    const image = source.slice(index).match(/^!\[([^\]]*)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/);
    if (image) {
      plain += image[0];
      index += image[0].length;
      continue;
    }
    const link = source.slice(index).match(/^\[([^\]]+)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/);
    if (link) {
      flush();
      const children = parseInline(link[1]);
      nodes.push(...applyMark(children, { type: "link", attrs: { href: link[2], ...(link[3] ? { title: link[3] } : {}) } }));
      index += link[0].length;
      continue;
    }
    let matched = false;
    for (const [delimiter, mark] of INLINE_DELIMITERS) {
      if (!source.startsWith(delimiter, index)) continue;
      const end = source.indexOf(delimiter, index + delimiter.length);
      if (end < 0 || end === index + delimiter.length) continue;
      const inner = source.slice(index + delimiter.length, end);
      if (inner.includes("\n")) continue;
      flush();
      nodes.push(...applyMark(parseInline(inner), { type: mark }));
      index = end + delimiter.length;
      matched = true;
      break;
    }
    if (matched) continue;
    plain += source[index];
    index += 1;
  }
  flush();
  return nodes;
}

function splitTableRow(line: string): string[] {
  let value = line.trim();
  if (value.startsWith("|")) value = value.slice(1);
  if (value.endsWith("|")) value = value.slice(0, -1);
  return value.split("|").map(cell => cell.trim());
}
function isTableSeparator(line: string): boolean {
  const cells = splitTableRow(line);
  return cells.length > 0 && cells.every(cell => /^:?-{3,}:?$/.test(cell));
}
function isHorizontalRule(line: string): boolean {
  return /^(?:\s*(?:\*\s*){3,}|\s*(?:-\s*){3,}|\s*(?:_\s*){3,})$/.test(line);
}
function isBlockStart(lines: string[], index: number): boolean {
  const line = lines[index] || "";
  return /^\s*```/.test(line) || /^\s*~~~/.test(line) ||
    /^#{1,6}\s+/.test(line) || /^\s*>/.test(line) ||
    /^\s*:::toggle\b/i.test(line) ||
    isHorizontalRule(line) ||
    /^\s*(?:[-*+]\s+|\d+[.)]\s+)/.test(line) ||
    (/^\s*\|/.test(line) && index + 1 < lines.length && isTableSeparator(lines[index + 1])) ||
    /^!\[[^\]]*\]\([^)]+\)\s*$/.test(line);
}

function parseList(lines: string[], start: number): { node: Node; next: number } {
  const first = lines[start].match(/^\s*(?:([-*+])|(\d+)[.)])\s+(.*)$/);
  if (!first) return { node: { type: "paragraph", content: parseInline(lines[start]) }, next: start + 1 };
  const ordered = Boolean(first[2]);
  const task = /^\s*[-*+]\s+\[([ xX])\]\s+/.test(lines[start]);
  const items: Node[] = [];
  let cursor = start;
  while (cursor < lines.length) {
    const match = lines[cursor].match(/^\s*(?:([-*+])|(\d+)[.)])\s+(.*)$/);
    if (!match || Boolean(match[2]) !== ordered) break;
    const taskMatch = lines[cursor].match(/^\s*[-*+]\s+\[([ xX])\]\s+(.*)$/);
    if (Boolean(taskMatch) !== task) break;
    const value = taskMatch ? taskMatch[2] : match[3];
    const item: Node = {
      type: task ? "taskItem" : "listItem",
      ...(task ? { attrs: { checked: taskMatch?.[1].toLowerCase() === "x" } } : {}),
      content: [{ type: "paragraph", content: parseInline(value) }],
    };
    items.push(item);
    cursor += 1;
  }
  if (task) return { node: { type: "taskList", content: items }, next: cursor };
  if (ordered) return { node: { type: "orderedList", attrs: { order: Number(first[2]) || 1 }, content: items }, next: cursor };
  return { node: { type: "bulletList", content: items }, next: cursor };
}

function parseBlocks(lines: string[]): Node[] {
  const output: Node[] = [];
  let index = 0;
  while (index < lines.length) {
    const line = lines[index];
    if (!line.trim()) { index += 1; continue; }

    const toggle = line.match(/^\s*:::toggle(?:\s+(.*))?$/i);
    if (toggle) {
      const label = (toggle[1] || "Toggle").trim();
      index += 1;
      const inner: string[] = [];
      while (index < lines.length && !/^\s*:::\s*$/.test(lines[index])) {
        inner.push(lines[index]);
        index += 1;
      }
      if (index < lines.length) index += 1;
      const blocks = parseBlocks(inner);
      output.push({ type: "toggleBlock", attrs: { label }, content: blocks.length ? blocks : [{ type: "paragraph" }] });
      continue;
    }

    const fence = line.match(/^\s*(```|~~~)\s*([^\s]*)?.*$/);
    if (fence) {
      const marker = fence[1];
      const language = fence[2] || "";
      index += 1;
      const code: string[] = [];
      while (index < lines.length && !new RegExp("^\\s*" + marker.replace(/~/g, "\\~") + "\\s*$").test(lines[index])) {
        code.push(lines[index]);
        index += 1;
      }
      if (index < lines.length) index += 1;
      output.push({ type: "codeBlock", attrs: language ? { language } : {}, content: code.length ? [{ type: "text", text: code.join("\n") }] : [] });
      continue;
    }

    const heading = line.match(/^\s*(#{1,6})\s+(.+?)\s*#*\s*$/);
    if (heading) {
      output.push({ type: "heading", attrs: { level: heading[1].length }, content: parseInline(heading[2]) });
      index += 1;
      continue;
    }

    if (isHorizontalRule(line)) {
      output.push({ type: "horizontalRule" });
      index += 1;
      continue;
    }

    if (/^\s*>/.test(line)) {
      const quote: string[] = [];
      while (index < lines.length && /^\s*>/.test(lines[index])) {
        quote.push(lines[index].replace(/^\s*> ?/, ""));
        index += 1;
      }
      const callout = quote[0]?.match(/^\[!(NOTE|INFO|TIP|WARNING|DANGER|IMPORTANT)\]\s*(.*)$/i);
      if (callout) {
        const blocks = parseBlocks(quote.slice(1));
        output.push({
          type: "callout",
          attrs: { kind: callout[1].toLowerCase(), title: callout[2].trim() || callout[1][0] + callout[1].slice(1).toLowerCase() },
          content: blocks.length ? blocks : [{ type: "paragraph" }],
        });
      } else {
        output.push({ type: "blockquote", content: parseBlocks(quote) });
      }
      continue;
    }

    const image = line.trim().match(/^!\[([^\]]*)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)$/);
    if (image) {
      output.push({ type: "image", attrs: { src: image[2], alt: image[1], ...(image[3] ? { title: image[3] } : {}) } });
      index += 1;
      continue;
    }

    if (/^\s*\|/.test(line) && index + 1 < lines.length && isTableSeparator(lines[index + 1])) {
      const header = splitTableRow(line);
      const rows: Node[] = [{
        type: "tableRow",
        content: header.map(cell => ({
          type: "tableHeader",
          attrs: { colspan: 1, rowspan: 1, colwidth: null },
          content: [{ type: "paragraph", content: parseInline(cell) }],
        })),
      }];
      index += 2;
      while (index < lines.length && /^\s*\|/.test(lines[index])) {
        const values = splitTableRow(lines[index]);
        rows.push({
          type: "tableRow",
          content: header.map((_, cellIndex) => ({
            type: "tableCell",
            attrs: { colspan: 1, rowspan: 1, colwidth: null },
            content: [{ type: "paragraph", content: parseInline(values[cellIndex] || "") }],
          })),
        });
        index += 1;
      }
      output.push({ type: "table", content: rows });
      continue;
    }

    if (/^\s*(?:[-*+]\s+|\d+[.)]\s+)/.test(line)) {
      const parsed = parseList(lines, index);
      output.push(parsed.node);
      index = parsed.next;
      continue;
    }

    const paragraph: string[] = [line.trim()];
    index += 1;
    while (index < lines.length && lines[index].trim() && !isBlockStart(lines, index)) {
      paragraph.push(lines[index].trim());
      index += 1;
    }
    output.push({ type: "paragraph", content: parseInline(paragraph.join(" ")) });
  }
  return output;
}

export function markdownToTiptapDocument(markdown: string): Document {
  const content = parseBlocks(markdown.replace(/\r\n/g, "\n").replace(/\r/g, "\n").split("\n"));
  return { type: "doc", content: content.length ? content : [{ type: "paragraph" }] };
}

function inlineToMarkdown(nodes: Node[] = []): string {
  return nodes.map(node => {
    if (node.type === "hardBreak") return "  \n";
    if (node.type === "image") return "![" + String(node.attrs?.alt || "") + "](" + String(node.attrs?.src || "") + ")";
    if (node.type !== "text") return blockToMarkdown(node);
    let value = node.text || "";
    for (const mark of node.marks || []) {
      if (mark.type === "bold") value = "**" + value + "**";
      else if (mark.type === "italic") value = "*" + value + "*";
      else if (mark.type === "strike") value = "~~" + value + "~~";
      else if (mark.type === "code") value = "`" + value.replace(/`/g, "\\`") + "`";
      else if (mark.type === "link" && typeof mark.attrs?.href === "string") value = "[" + value + "](" + mark.attrs.href + ")";
      else if (mark.type === "underline") value = "<u>" + value + "</u>";
      else if (mark.type === "highlight") value = "==" + value + "==";
    }
    return value;
  }).join("");
}

function listItemToMarkdown(item: Node, marker: string): string {
  const content = item.content || [];
  const first = content[0];
  const firstText = first ? (first.type === "paragraph" ? inlineToMarkdown(first.content) : blockToMarkdown(first)) : "";
  const rest = content.slice(1).map(block => blockToMarkdown(block).split("\n").map(line => "  " + line).join("\n"));
  return marker + firstText + (rest.length ? "\n" + rest.join("\n") : "");
}

function blockToMarkdown(node: Node): string {
  const children = node.content || [];
  switch (node.type) {
    case "doc": return children.map(blockToMarkdown).filter(Boolean).join("\n\n");
    case "paragraph": return inlineToMarkdown(children);
    case "heading": return "#".repeat(Math.max(1, Math.min(6, Number(node.attrs?.level) || 1))) + " " + inlineToMarkdown(children);
    case "bulletList": return children.map(item => listItemToMarkdown(item, "- ")).join("\n");
    case "orderedList": {
      const start = Math.max(1, Number(node.attrs?.order) || 1);
      return children.map((item, index) => listItemToMarkdown(item, String(start + index) + ". ")).join("\n");
    }
    case "taskList": return children.map(item => listItemToMarkdown(item, Boolean(item.attrs?.checked) ? "- [x] " : "- [ ] ")).join("\n");
    case "blockquote": return children.map(blockToMarkdown).join("\n").split("\n").map(line => "> " + line).join("\n");
    case "callout": {
      const kind = String(node.attrs?.kind || "note").toUpperCase();
      const title = String(node.attrs?.title || "Note");
      const body = children.map(blockToMarkdown).join("\n").split("\n").filter((line, index, rows) => line || index < rows.length - 1)
        .map(line => "> " + line).join("\n");
      return "> [!" + kind + "] " + title + (body ? "\n" + body : "");
    }
    case "toggleBlock": {
      const label = String(node.attrs?.label || "Toggle");
      const body = children.map(blockToMarkdown).join("\n\n");
      return ":::toggle " + label + "\n" + body + "\n:::";
    }
    case "codeBlock": {
      const code = children.map(child => child.text || "").join("");
      const marker = code.includes("```") ? "~~~~" : "```";
      const language = typeof node.attrs?.language === "string" ? node.attrs.language : "";
      return marker + language + "\n" + code + "\n" + marker;
    }
    case "horizontalRule": return "---";
    case "image": return "![" + String(node.attrs?.alt || "") + "](" + String(node.attrs?.src || "") + ")";
    case "table": {
      const rows = children.map(row => (row.content || []).map(cell => {
        const paragraph = cell.content?.find(child => child.type === "paragraph");
        return inlineToMarkdown(paragraph?.content || []);
      }));
      if (!rows.length) return "";
      const width = Math.max(...rows.map(row => row.length));
      const header = Array.from({ length: width }, (_, index) => rows[0][index] || "");
      const body = rows.slice(1).map(row => Array.from({ length: width }, (_, index) => row[index] || ""));
      const render = (row: string[]) => "| " + row.map(cell => cell.replace(/\|/g, "\\|")).join(" | ") + " |";
      return [render(header), render(Array.from({ length: width }, () => "---")), ...body.map(render)].join("\n");
    }
    default: return children.map(blockToMarkdown).join("\n");
  }
}

export function tiptapDocumentToMarkdown(document: unknown): string {
  if (!document || typeof document !== "object") return "";
  return blockToMarkdown(document as Node).trim();
}
