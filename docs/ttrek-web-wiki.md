# Wiki commands

Mount `ttrek-web-wiki` with accounts. Use `default` for an unnamed mount or the declared instance ID for a named mount. Content paths start at `/` inside that instance.

## wiki list instance folder ?page?

Returns up to 20 child entries with `path`, `title`, `item_type` and `revision`. Page numbering starts at 1.

## wiki get instance path

Returns the active item’s `path`, `parent_path`, `item_type`, `title`, `markdown`, `revision` and `updated_at`. Unknown instances and missing content raise 404.

## wiki get_edit_url instance path ?-sections | -section key?

Call this from a GET handler to link to the mounted editor for an existing wiki page. Use `default` for an unnamed mount. The command returns a local URL using the selected mount’s prefix, or an empty string if the page is missing, is a folder, or the current visitor lacks edit permission. Render the link only when the URL is nonempty.

| Call | What the editor can change |
| --- | --- |
| `wiki get_edit_url guide /visit` | The title and complete Markdown document, including its outline. |
| `wiki get_edit_url guide /visit -sections` | All section bodies in document order, with a labeled editor under each original heading. |
| `wiki get_edit_url guide /visit -section opening_hours` | Only the body under the heading with the key `opening_hours`. |

For a mount named `guide` at `/handbook`, the last call returns `/handbook/_edit/visit?section=opening_hours` for an authorized editor. The all-sections URL ends in `?sections=1`. Both forms keep the headings, page title, preamble, and unselected bodies in place. Publishing checks the page revision and CSRF token. If another editor saved first, reload before reapplying the change. Use **Edit the full page** to add or rename headings, or to edit a page with no headings.

Use the same normalized key as the page layout. The single-section route returns 404 for a missing key and 409 when several headings share it. The all-sections form lets you edit each occurrence separately.

## wiki create instance parent fields

Creates a page under an existing folder and returns its local browser URL. With `wiki_allow_create false`, the command raises `TTREK DATA 403`. Enable creation on the mount and supply `title`, `markdown`, and the submitted `csrf` token. Supply a permanent child `slug` to choose the wiki path independently of the title. For example, `wiki create default / [dict create slug school title {Το σχολείο μας} markdown $text csrf $token]` publishes at the wiki content path `/school`. Omitting `slug` uses the initial title for compatibility. The editor’s attachment fields are available when a files library is configured.

## wiki edit instance path fields

Updates the page and returns its local browser URL. Supply `title`, `markdown`, `csrf`, and the displayed `revision`. A stale edit raises 409. Both writes require a writable signed-in POST and use the mounted editor’s authorization and CSRF callbacks.

```tcl
set item [wiki get default $path]
set title [dict get $item title]
```
