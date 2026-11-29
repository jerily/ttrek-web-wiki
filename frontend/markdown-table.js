import { $createParagraphNode, $getSelection, $isRangeSelection } from "lexical";
import { $convertFromMarkdownString, $convertToMarkdownString, INLINE_CODE } from "@lexical/markdown";
import {
  $createTableCellNode, $createTableNode, $createTableRowNode,
  $deleteTableColumnAtSelection, $deleteTableRowAtSelection, $findCellNode,
  $insertTableColumnAtSelection, $insertTableRowAtSelection, $isTableNode,
  TableCellHeaderStates, TableCellNode, TableNode, TableRowNode,
} from "@lexical/table";

const delimiters = { left: ":---", center: ":---:", right: "---:" };
const startsBlock = /^ {0,3}(?:>|#{1,6}(?:\s|$)|(?:[-*+]|\d{1,9}[.)])(?:\s|$)|([-*_])(?:\s*\1){2,}\s*$)/;

function splitRow(line) {
  const cells = line.trim().split(/(?<!\\)\|/);
  if (cells.length > 1 && cells[0] === "") cells.shift();
  if (cells.length && cells.at(-1) === "") cells.pop();
  return cells.map(cell => cell.trim().replace(/\\\|/g, "|"));
}

// Return only tables we can represent without discarding source cells.
export function readTable(lines, start) {
  const header = lines[start];
  const divider = lines[start + 1] || "";
  // A bare run of hyphens is a Setext heading underline.
  if (!/[|:]/.test(divider) || !/^[ |:\t-]+$/.test(divider) ||
      !header.trim() || startsBlock.test(header)) return null;
  const columns = splitRow(divider);
  const rows = [splitRow(header)];
  if (!columns.length || rows[0].length !== columns.length ||
      !columns.every(cell => /^:?-+:?$/.test(cell))) return null;

  let end = start + 1;
  let implicitCells = 0;
  while (end + 1 < lines.length && lines[end + 1].trim() && !startsBlock.test(lines[end + 1])) {
    const cells = splitRow(lines[++end]);
    if (!cells.length || cells.length > columns.length) return null;
    // A very wide header followed by many short rows can otherwise expand a
    // small source document into millions of empty editable DOM cells.
    implicitCells += columns.length - cells.length;
    if (implicitCells > 10000) return null;
    rows.push(cells);
  }
  const alignments = columns.map(cell => cell.startsWith(":")
    ? (cell.endsWith(":") ? "center" : "left")
    : (cell.endsWith(":") ? "right" : ""));
  return { rows, alignments, end };
}

export function tableTransformer(inlineTransformers) {
  const cellTransformers = [INLINE_CODE, ...inlineTransformers];
  return {
    type: "multiline-element",
    dependencies: [TableNode, TableRowNode, TableCellNode],
    regExpStart: /\S/,
    handleImportAfterStartMatch({ lines, rootNode, startLineIndex }) {
      const table = readTable(lines, startLineIndex);
      if (!table) return null;
      const node = $createTableNode();
      rootNode.append(node);
      table.rows.forEach((values, index) => {
        const row = $createTableRowNode();
        node.append(row);
        table.alignments.forEach((align, col) => {
          const cell = $createTableCellNode(index === 0 ? TableCellHeaderStates.ROW : TableCellHeaderStates.NO_STATUS);
          row.append(cell);
          $convertFromMarkdownString(values[col] || "", cellTransformers, cell);
          cell.getFirstChild().setFormat(align);
        });
      });
      return [true, table.end];
    },
    export(node) {
      if (!$isTableNode(node)) return null;
      const rows = node.getChildren();
      const divider = rows[0].getChildren().map(cell => delimiters[cell.getFirstChild().getFormatType()] || "---");
      const lines = rows.map(row => row.getChildren().map(cell =>
        $convertToMarkdownString(cellTransformers, cell).replace(/\n+/g, " ").replace(/\|/g, "\\|")));
      lines.splice(1, 0, divider);
      return lines.map(cells => `| ${cells.join(" | ")} |`).join("\n");
    },
  };
}

export function selectedCell() {
  const selection = $getSelection();
  if (!$isRangeSelection(selection)) return null;
  const cell = $findCellNode(selection.anchor.getNode());
  return cell && cell.is($findCellNode(selection.focus.getNode())) ? cell : null;
}

// GFM cells are single-line. Enter moves down the column and exits the last row.
export function moveBelowCell() {
  const cell = selectedCell();
  if (!cell) return false;
  const row = cell.getParentOrThrow();
  const nextRow = row.getNextSibling();
  if (nextRow) {
    nextRow.getChildAtIndex(cell.getIndexWithinParent()).selectStart();
  } else {
    const table = row.getParentOrThrow();
    const next = table.getNextSibling() || table.insertAfter($createParagraphNode());
    next.selectStart();
  }
  return true;
}

export function editTable(action, cell) {
  const row = cell.getParentOrThrow();
  const table = row.getParentOrThrow();
  const header = table.getFirstChild();
  if (action === "row") {
    const added = $insertTableRowAtSelection();
    added.getChildren().forEach((newCell, index) => {
      newCell.getFirstChild().setFormat(header.getChildAtIndex(index).getFirstChild().getFormatType());
    });
    added.selectStart();
  } else if (action === "column") {
    $insertTableColumnAtSelection();
  } else if (action === "delete-row") {
    if (row.is(header)) return;
    $deleteTableRowAtSelection();
  } else if (action === "delete-column") {
    $deleteTableColumnAtSelection();
  } else if (action === "delete-table") {
    table.selectPrevious();
    table.remove();
  } else if (action in delimiters || action === "default") {
    const index = cell.getIndexWithinParent();
    for (const tableRow of table.getChildren()) {
      tableRow.getChildAtIndex(index).getFirstChild().setFormat(action === "default" ? "" : action);
    }
  }
}
