# Wiki commands

Mount `ttrek-web-wiki` with accounts. Use `default` for an unnamed mount or the declared instance ID for a named mount. Content paths start at `/` inside that instance.

## wiki list instance folder ?page?

Returns up to 20 child entries with `path`, `title`, `item_type` and `revision`. Page numbering starts at 1.

## wiki get instance path

Returns the active item’s `path`, `parent_path`, `item_type`, `title`, `markdown`, `revision` and `updated_at`. Unknown instances and missing content raise 404.

## wiki create instance parent fields

Creates a page under an existing folder and returns its local browser URL. Enable creation on the mount and supply `title`, `markdown`, and the submitted `csrf` token. The editor’s attachment fields are available when a files library is configured.

## wiki edit instance path fields

Updates the page and returns its local browser URL. Supply `title`, `markdown`, `csrf`, and the displayed `revision`. A stale edit raises 409. Both writes require a writable signed-in POST and use the mounted editor’s authorization and CSRF callbacks.

```tcl
set item [wiki get default $path]
set title [dict get $item title]
```
