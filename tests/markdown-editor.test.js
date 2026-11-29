import assert from "node:assert/strict";
import test from "node:test";
import { createEditor, $getRoot } from "lexical";
import { $convertFromMarkdownString, $convertToMarkdownString } from "@lexical/markdown";
import { LinkNode } from "@lexical/link";
import { ListNode, ListItemNode } from "@lexical/list";
import { HeadingNode, QuoteNode } from "@lexical/rich-text";
import { TableNode, TableRowNode, TableCellNode } from "@lexical/table";
import { AttachmentImageNode } from "../frontend/attachment-image.js";
import { createTransformers, requiresSourceMode } from "../frontend/markdown-format.js";

const url = "/handbook/files/read/file_123";
const images = new Map([[url, "photo.png"]]);
const transformers = createTransformers(images);

function importMarkdown(markdown) {
  assert.equal(requiresSourceMode(markdown, images), false);
  const editor = createEditor({
    nodes: [LinkNode, ListNode, ListItemNode, HeadingNode, QuoteNode,
      TableNode, TableRowNode, TableCellNode, AttachmentImageNode],
    onError(error) { throw error; },
  });
  editor.update(() => $convertFromMarkdownString(markdown, transformers), { discrete: true });
  return editor;
}

test("table cells retain inline markup, alignment, literal pipes and empty columns", () => {
  const markdown = [
    "Intro", "", "Name | Detail", ":-- | --:",
    "**one** | `two\\|three`", "short", "", "Following paragraph",
  ].join("\n");
  const expected = [
    "Intro", "", "| Name | Detail |", "| :--- | ---: |",
    "| **one** | `two\\|three` |", "| short |  |", "", "Following paragraph",
  ].join("\n");
  importMarkdown(markdown).read(() => {
    const table = $getRoot().getChildAtIndex(1);
    assert.ok(table instanceof TableNode);
    const cell = table.getChildAtIndex(1).getChildAtIndex(1);
    assert.equal(cell.getTextContent(), "two|three");
    assert.equal(cell.getFirstDescendant().hasFormat("code"), true);
    assert.equal(cell.getFirstChild().getFormatType(), "right");
    assert.equal($convertToMarkdownString(transformers), expected);
  });
});

test("attachment images round-trip inline and in a table with their original labels and titles", () => {
  const image = `![photo \\[2\\]](${url} "Alt view")`;
  const markdown = `Before ${image} after.\n\n| Photo |\n| --- |\n| ${image} |`;
  importMarkdown(markdown).read(() => {
    assert.ok($getRoot().getFirstChild().getChildAtIndex(1) instanceof AttachmentImageNode);
    assert.ok($getRoot().getLastChild().getLastDescendant() instanceof AttachmentImageNode);
    assert.equal($convertToMarkdownString(transformers), markdown);
  });
});

test("header-only and single-column GFM tables import as tables", () => {
  for (const markdown of ["Label\n| - |", "A | B\n- | :-:", "||\n|-|"]) {
    importMarkdown(markdown).read(() => assert.ok($getRoot().getFirstChild() instanceof TableNode));
  }
});

test("unsupported Markdown and images outside this page's attachments stay in source mode", () => {
  for (const markdown of [
    "A | B\n---", "| A | B |\n| --- |", "| A |\n| --- |\n| extra | content |",
    "- item\n  | Nested |\n  | --- |", "| A |\n| --- |\n| <b>HTML</b> |",
    "![outside](https://example.org/photo.png)", "![other](/another/files/read/id)",
    `[![photo](${url})](/link)`, `**![photo](${url})**`, "![photo][ref]", "```\ncode\n```",
  ]) assert.equal(requiresSourceMode(markdown, images), true, markdown);
  assert.equal(requiresSourceMode(`![photo](${url})`, new Map()), true);
});
