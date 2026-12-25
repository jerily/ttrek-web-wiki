# Wiki commands

Mount `ttrek-web-wiki` with accounts. Use `default` for an unnamed mount or the declared instance ID for a named mount. Content paths start at `/` inside that instance.

## wiki list instance folder ?page?

Returns up to 20 child entries with `path`, `title`, `item_type` and `revision`. Page numbering starts at 1.

## wiki get instance path

Returns the active item’s `path`, `parent_path`, `item_type`, `title`, `markdown`, `revision` and `updated_at`. Unknown instances and missing content raise 404.

## wiki get_edit_url instance path

Returns a local URL for editing the title and complete Markdown document of an existing page. For example, `wiki get_edit_url guide /visit` returns `/handbook/_edit/visit` when the `guide` instance is mounted at `/handbook` and the visitor may edit the page. A folder, missing page or visitor without edit permission yields an empty string. Show the link only when the result is nonempty.

## wiki create instance parent fields

Creates a page under an existing folder and returns its local browser URL. With `wiki_allow_create false`, the command raises `TTREK DATA 403`. Enable creation on the mount and supply `title`, `markdown`, and the submitted `csrf` token. Supply a permanent child `slug` to choose the wiki path independently of the title. For example, `wiki create default / [dict create slug school title {Το σχολείο μας} markdown $text csrf $token]` publishes at the wiki content path `/school`. Omitting `slug` uses the initial title for compatibility. The editor’s attachment fields are available when a files library is configured.

## wiki edit instance path fields

Updates the page and returns its local browser URL. Supply `title`, `markdown`, `csrf`, and the displayed `revision`. A stale edit raises 409. Both writes require a writable signed-in POST and use the mounted editor’s authorization and CSRF callbacks.

```tcl
set item [wiki get default $path]
set title [dict get $item title]
```
