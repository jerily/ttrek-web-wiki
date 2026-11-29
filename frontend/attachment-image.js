import {
  $create, $getNearestNodeFromDOMNode, $getNodeByKey, $getRoot, $getSelection, $getState, $getStateChange,
  $nodesOfType, $isNodeSelection, $isRangeSelection, $setSelection, $setState, createState, DecoratorNode,
} from "lexical";

// Keep the original label and optional title when editing surrounding Markdown.
const imageSyntax = /!\[((?:\\.|[^\\[\]\n])*)\]\((\/[^\s()<>\\]*)(\s+"(?:\\.|[^"\\\n])*")?\)/;
const imageSource = createState("markdown", { parse: value => typeof value === "string" ? value : "" });
const availableByEditor = new WeakMap();

function imageAlt(label) {
  return label.replace(/\\([!-/:-@\[-`{-~])/g, "$1");
}

export class AttachmentImageNode extends DecoratorNode {
  $config() {
    return this.config("attachment-image", { extends: DecoratorNode, stateConfigs: [{ stateConfig: imageSource }] });
  }
  getTextContent() {
    return $getState(this, imageSource);
  }
  createDOM(config, editor) {
    const img = document.createElement("img");
    const match = this.getTextContent().match(imageSyntax);
    if (match && availableByEditor.get(editor)?.has(match[2])) {
      img.src = match[2];
      img.alt = imageAlt(match[1]);
    }
    img.className = "markdown-editor__image";
    img.draggable = false;
    return img;
  }
  updateDOM(previous) {
    return $getStateChange(this, previous, imageSource) !== null;
  }
}

function createImage(source) {
  return $setState($create(AttachmentImageNode), imageSource, source);
}

export function attachmentTransformer(images) {
  return {
    type: "text-match",
    dependencies: [AttachmentImageNode],
    importRegExp: imageSyntax,
    regExp: imageSyntax,
    replace(text, match) {
      if (images.has(match[2])) text.replace(createImage(match[0]));
    },
    export: node => node instanceof AttachmentImageNode ? node.getTextContent() : null,
  };
}

// Leave other image syntaxes and images nested in link labels in source mode.
export function maskAttachmentImages(line, images) {
  if (!line.includes("![")) return line;
  const masked = line.replaceAll(new RegExp(imageSyntax, "g"), (source, label, url) =>
    images.has(url) ? "\uFFFC" : source);
  return /([*_]+)(?=\S)[^*_]*\uFFFC[^*_]*(?<=\S)\1|\\\uFFFC|\[[^\]]*\uFFFC[^\]]*\][(\[]/.test(masked) ? line : masked;
}

export function setupAttachmentImages(form, editor, images, changed) {
  availableByEditor.set(editor, images);
  const dialog = form?.querySelector("[data-attachment-image-dialog]");
  if (!dialog) return null;
  const fileSelect = dialog.querySelector("select");
  const altInput = dialog.querySelector("input");
  const apply = dialog.querySelector("[data-image-apply]");
  const remove = dialog.querySelector("[data-image-remove]");
  const pickerField = form.querySelector('[data-file-selection][name="attachment"]');
  const detach = form.querySelector('[name="remove_attachment"]');
  const pending = new Map();
  const feedback = form.querySelector("[data-image-feedback]");
  let savedSelection;
  editor.registerUpdateListener(({ editorState }) => {
    editorState.read(() => {
      const selection = $getSelection();
      if (selection && !dialog.open) savedSelection = selection.clone();
    });
  });
  let editingKey;
  let original;

  function refresh() {
    feedback.hidden = true;
    images.clear();
    for (const option of detach?.querySelectorAll("[data-image-url]") || []) {
      if (option.value !== detach.value) images.set(option.dataset.imageUrl, option.textContent);
    }
    // The picker reports the resolved read URL and MIME of its last selection,
    // including after an upload or a visibility change creates a new file ID.
    const ids = pickerField?.value.split(",").filter(Boolean) || [];
    if (ids.length && /^image\/(png|jpeg|gif|webp)$/.test(pickerField.dataset.mime)) {
      pending.set(ids.at(-1), [pickerField.dataset.url, pickerField.dataset.filename]);
    }
    for (const [id, item] of pending) {
      if (ids.includes(id)) images.set(...item);
      else pending.delete(id);
    }
    changed();
  }

  form.addEventListener("submit", event => {
    if (editor.getRootElement().hidden) return;
    const missing = editor.read(() => $nodesOfType(AttachmentImageNode).some(node =>
      !images.has(node.getTextContent().match(imageSyntax)?.[2])));
    feedback.hidden = !missing;
    if (missing) {
      event.preventDefault();
      feedback.focus();
    }
  });
  pickerField?.addEventListener("change", refresh);
  detach?.addEventListener("change", refresh);
  refresh();

  function open(clickedKey) {
    editor.read(() => {
      const selection = $getSelection() || savedSelection;
      const image = clickedKey ? $getNodeByKey(clickedKey)
        : $isNodeSelection(selection) ? selection.getNodes()[0] : null;
      editingKey = image instanceof AttachmentImageNode ? image.getKey() : null;
      original = editingKey ? image.getTextContent().match(imageSyntax) : null;
      savedSelection = selection?.clone();
    });
    fileSelect.replaceChildren(...Array.from(images, ([url, name]) => new Option(name, url)));
    if (original && images.has(original[2])) fileSelect.value = original[2];
    altInput.value = original ? imageAlt(original[1]) : images.get(fileSelect.value) || "";
    apply.disabled = !images.size;
    remove.hidden = !editingKey;
    dialog.querySelector("[data-image-empty]").hidden = images.size > 0;
    dialog.showModal();
  }

  fileSelect.addEventListener("change", () => {
    if (!editingKey) altInput.value = images.get(fileSelect.value) || "";
  });
  dialog.querySelector("[data-image-cancel]").addEventListener("click", () => dialog.close());
  function finish(deleting) {
    if (!deleting && !images.has(fileSelect.value)) return;
    dialog.close();
    feedback.hidden = true;
    editor.update(() => {
      if (savedSelection) $setSelection(savedSelection);
      const image = editingKey ? $getNodeByKey(editingKey) : null;
      if (deleting) {
        image?.remove();
        return;
      }
      const label = original && altInput.value === imageAlt(original[1]) ? original[1]
        : altInput.value.replace(/[\\[\]*_`~<>&]/g, "\\$&");
      const source = `![${label}](${fileSelect.value}${original?.[3] || ""})`;
      if (image) $setState(image, imageSource, source).selectNext();
      else {
        const selection = $getSelection();
        const range = $isRangeSelection(selection) ? selection : $getRoot().selectEnd();
        range.insertNodes([createImage(source)]);
      }
    });
    editor.focus();
  }
  apply.addEventListener("click", () => finish(false));
  remove.addEventListener("click", () => finish(true));
  dialog.addEventListener("keydown", event => {
    if (event.key === "Enter" && event.target === altInput) {
      event.preventDefault();
      apply.click();
    }
  });
  editor.getRootElement().addEventListener("click", event => {
    if (!event.target.closest?.(".markdown-editor__image")) return;
    const key = editor.read(() => $getNearestNodeFromDOMNode(event.target)?.getKey());
    if (key) open(key);
  });
  return open;
}
