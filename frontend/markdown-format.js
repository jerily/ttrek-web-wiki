import {
  BOLD_STAR, BOLD_UNDERSCORE, HEADING, ITALIC_STAR, ITALIC_UNDERSCORE, LINK,
  ORDERED_LIST, QUOTE, UNORDERED_LIST,
} from "@lexical/markdown";
import { $findCellNode } from "@lexical/table";
import { attachmentTransformer, maskAttachmentImages } from "./attachment-image.js";
import { readTable, tableTransformer } from "./markdown-table.js";

const blocks = [HEADING, QUOTE, UNORDERED_LIST, ORDERED_LIST];
const inline = [BOLD_STAR, BOLD_UNDERSCORE, ITALIC_STAR, ITALIC_UNDERSCORE, LINK];
// GFM cells contain only inline Markdown, even when a cell starts with "# " or "- ".
export const shortcuts = [...blocks.map(transformer => ({
  ...transformer,
  replace(parent, ...args) {
    if ($findCellNode(parent)) return false;
    return transformer.replace(parent, ...args);
  },
})), ...inline];

export function createTransformers(images) {
  const cellInline = [attachmentTransformer(images), ...inline];
  return [tableTransformer(cellInline), ...blocks, ...cellInline];
}

export function requiresSourceMode(markdown, images) {
  const lines = markdown.replace(/\r\n?/g, "\n").split("\n");
  const unsupported = /`|~~~|!\[|<[^>]+>|^ {4}\S|^\t|^\s*\[[^\]]+\]:|^\s*([-*_])(?:\s*\1){2,}\s*$|~~|^\s*[-*+] \[[ xX]\]/;
  for (let i = 0; i < lines.length; i++) {
    const table = readTable(lines, i);
    if (table) {
      // A table inside a list or quote needs a nested block transformer.
      if (/^\s/.test(lines[i])) return true;
      for (const row of table.rows) {
        for (const cell of row) {
          // Lexical can round-trip single-backtick spans with plain content.
          const inline = maskAttachmentImages(cell, images).replace(/(?<![\\`])`(?!\s)[^`\\]+(?<!\s)`(?!`)/g, "");
          if (/`|!\[|<[^>]+>|~~/.test(inline)) return true;
        }
      }
      if (lines.slice(i, table.end + 1).some(line => /^ {4}|^\t/.test(line))) return true;
      i = table.end;
    } else {
      const line = maskAttachmentImages(lines[i], images);
      if (unsupported.test(line) || line.includes("|")) return true;
    }
  }
  return false;
}
