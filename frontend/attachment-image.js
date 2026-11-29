import {
  $create, $getNearestNodeFromDOMNode, $getNodeByKey, $getRoot, $getSelection, $getState, $getStateChange,
  $nodesOfType, $isNodeSelection, $isRangeSelection, $setSelection, $setState, COMMAND_PRIORITY_HIGH,
  createState, DecoratorNode, KEY_ENTER_COMMAND,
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
    img.title = "Edit image";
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
  const picker = form?.querySelector("[data-editor-image-picker]");
  const field = form?.querySelector('[data-file-selection][name="attachment"]');
  const filePicker = field?.closest("[data-files-picker]");
  if (!picker?.openImagePicker || !filePicker?.getSelectedFiles) return null;

  const surface = editor.getRootElement();
  const feedback = form.querySelector("[data-image-feedback]");
  const excluded = new Set();
  let lastSelection;
  let selectedImageKey;
  let picking = false;

  function addImage(item) {
    if (!excluded.has(item.id) && /^image\/(png|jpeg|gif|webp)$/.test(item.mime)) {
      images.set(item.url, item);
    }
  }

  function refresh() {
    images.clear();
    excluded.clear();
    for (const row of form.querySelectorAll("[data-attached-file]")) {
      const { id, url, filename, mime } = row.dataset;
      if (row.querySelector('[name="remove_attachment"]')?.checked) excluded.add(id);
      else addImage({ id, url, filename, mime });
    }
    for (const item of filePicker.getSelectedFiles()) addImage(item);
    feedback.hidden = true;
    changed();
  }

  form.addEventListener("change", event => {
    if (event.target === field || event.target.matches('[name="remove_attachment"]')) refresh();
  });
  form.addEventListener("submit", event => {
    if (picking) {
      event.preventDefault();
      return;
    }
    if (surface.hidden) return;
    const missing = editor.read(() => $nodesOfType(AttachmentImageNode).some(node =>
      !images.has(node.getTextContent().match(imageSyntax)?.[2])));
    feedback.hidden = !missing;
    if (missing) {
      event.preventDefault();
      feedback.focus();
    }
  });
  refresh();

  editor.registerUpdateListener(({ editorState }) => {
    editorState.read(() => {
      const selection = $getSelection();
      if (selection && !picking) lastSelection = selection.clone();
      const node = $isNodeSelection(selection) && selection.getNodes()[0];
      const key = node instanceof AttachmentImageNode ? node.getKey() : null;
      if (key !== selectedImageKey) {
        if (selectedImageKey) editor.getElementByKey(selectedImageKey)?.classList.remove("is-selected");
        if (key) editor.getElementByKey(key)?.classList.add("is-selected");
        selectedImageKey = key;
      }
    });
  });

  async function open(clickedKey) {
    if (picking) return;
    const { bookmark, key, original } = editor.read(() => {
      const selection = $getSelection() || lastSelection;
      const node = clickedKey ? $getNodeByKey(clickedKey)
        : $isNodeSelection(selection) ? selection.getNodes()[0] : null;
      const image = node instanceof AttachmentImageNode ? node : null;
      return {
        bookmark: selection?.clone(),
        key: image?.getKey(),
        original: image?.getTextContent().match(imageSyntax),
      };
    });
    picking = true;
    try {
      const result = await picker.openImagePicker({
        items: Array.from(images.values()),
        excludeIds: excluded,
        currentUrl: original?.[2],
        alt: original ? imageAlt(original[1]) : "",
        stage: item => filePicker.stageFile(item),
      });

      surface.focus({ preventScroll: true });
      editor.update(() => {
        if (bookmark) $setSelection(bookmark);
        if (!result) return;
        const image = key ? $getNodeByKey(key) : null;
        if (result.action === "remove") {
          image?.selectNext(0, 0);
          image?.remove();
          return;
        }
        if (!images.has(result.item.url)) return;
        const label = original && result.alt === imageAlt(original[1]) ? original[1]
          : result.alt.replace(/[\\[\]*_`~<>&]/g, "\\$&");
        const source = `![${label}](${result.item.url}${original?.[3] || ""})`;
        if (image) {
          $setState(image, imageSource, source).selectNext(0, 0);
        } else {
          const range = $getSelection();
          ($isRangeSelection(range) ? range : $getRoot().selectEnd()).insertNodes([createImage(source)]);
        }
      }, { discrete: true });
    } finally {
      picking = false;
      editor.focus();
    }
  }

  surface.addEventListener("click", event => {
    if (!event.target.closest?.(".markdown-editor__image")) return;
    const key = editor.read(() => $getNearestNodeFromDOMNode(event.target)?.getKey());
    if (key) open(key);
  });
  editor.registerCommand(KEY_ENTER_COMMAND, event => {
    const selection = $getSelection();
    const node = $isNodeSelection(selection) && selection.getNodes()[0];
    if (!(node instanceof AttachmentImageNode)) return false;
    event?.preventDefault();
    const key = node.getKey();
    queueMicrotask(() => open(key));
    return true;
  }, COMMAND_PRIORITY_HIGH);
  return open;
}
