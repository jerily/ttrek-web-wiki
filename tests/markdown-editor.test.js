import assert from "node:assert/strict";
import test from "node:test";
import { createEditor, $getRoot } from "lexical";
import { $convertFromMarkdownString, $convertToMarkdownString } from "@lexical/markdown";
import { LinkNode } from "@lexical/link";
import { ListNode, ListItemNode } from "@lexical/list";
import { HeadingNode, QuoteNode } from "@lexical/rich-text";
import { TableNode, TableRowNode, TableCellNode } from "@lexical/table";
import { AttachmentImageNode, setupAttachmentImages } from "../frontend/attachment-image.js";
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

test("the image picker inserts at the caret, edits existing embeds, and keeps file selection independent", async t => {
  const saved = { id: "saved", url, mime: "image/png", filename: "photo.png" };
  const pending = { id: "pending", url: url + "_pending", mime: "image/webp", filename: "map.webp" };
  const uploaded = { id: "resolved", url: url + "_resolved", mime: "image/jpeg", filename: "new.jpg" };
  const staged = [pending, { id: "pdf", url: url + "_pdf", mime: "application/pdf", filename: "notes.pdf" }];
  const radio = { checked: false };
  const row = { dataset: saved, querySelector: () => radio };
  const feedback = { hidden: true, focus() {} };
  let choose;
  const picker = { openImagePicker: options => choose(options) };
  const listeners = new Map();
  const notify = () => listeners.get("change")({ target: field });
  const filePicker = {
    getSelectedFiles: () => staged,
    stageFile(item) { staged.push(item); notify(); },
  };
  const field = { closest: () => filePicker };
  const elements = {
    "[data-editor-image-picker]": picker,
    '[data-file-selection][name="attachment"]': field,
    "[data-image-feedback]": feedback,
  };
  const form = {
    querySelector: selector => elements[selector],
    querySelectorAll: () => [row],
    addEventListener: (type, handler) => listeners.set(type, handler),
  };
  const original = `![old \\[label\\]](${url} "A title")`;
  const markdown = `Before after ${original}`;
  const editor = importMarkdown(markdown);
  const rootElement = t.mock.method(editor, "getRootElement", () => ({ focus() {}, addEventListener() {} }));
  const available = new Map();
  const open = setupAttachmentImages(form, editor, available, () => {});
  rootElement.mock.restore();
  const serialize = () => editor.read(() => $convertToMarkdownString(createTransformers(available)));
  const existingKey = editor.read(() => $getRoot().getFirstChild().getLastChild().getKey());
  editor.update(() => $getRoot().getFirstDescendant().select(7, 7), { discrete: true });
  choose = ({ items }) => {
    assert.deepEqual(items.map(item => item.id), ["saved", "pending"]);
    const submit = new Event("submit", { cancelable: true });
    listeners.get("submit")(submit);
    assert.ok(submit.defaultPrevented);
    return null;
  };
  await open();
  assert.equal(serialize(), markdown);

  choose = ({ stage }) => {
    stage(uploaded);
    return { action: "apply", item: uploaded, alt: "New [view]" };
  };
  await open();
  assert.equal(serialize(), `Before ![New \\[view\\]](${uploaded.url})after ${original}`);

  choose = ({ currentUrl, alt }) => {
    assert.equal(currentUrl, saved.url);
    assert.equal(alt, "old [label]");
    return { action: "apply", item: pending, alt };
  };
  await open(existingKey);
  assert.ok(serialize().endsWith(`![old \\[label\\]](${pending.url} "A title")`));
  choose = () => ({ action: "remove" });
  await open(existingKey);
  assert.deepEqual(staged.map(item => item.id), ["pending", "pdf", "resolved"]);
  assert.ok(!serialize().includes(pending.url));

  radio.checked = true;
  notify();
  choose = ({ items, excludeIds }) => {
    assert.deepEqual(items.map(item => item.id), ["pending", "resolved"]);
    assert.deepEqual([...excludeIds], ["saved"]);
    return null;
  };
  await open();
  staged.pop();
  notify();
  const submit = new Event("submit", { cancelable: true });
  listeners.get("submit")(submit);
  assert.ok(submit.defaultPrevented);
  assert.equal(feedback.hidden, false);
});
