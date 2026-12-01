# ttrek-web-wiki mount and schema contract

The package provides `::ttrek::web::wiki::mount` in `library/mount.tcl` and
`::ttrek::web::wiki::initdb` in `library/initdb.tcl`. The package loader sources both.
The implementations, persistence, rendering, templates and assets belong to
ttrek-web-wiki. No other web application package or commons content package is required.

```tcl
package require ttrek-web-wiki
::ttrek::web::wiki::initdb $connection
set store [::ttrek::web::wiki::create -connection $connection -domain example.test]
::ttrek::web::wiki::mount $router -store $store -prefix /wiki
```

`initdb connection` creates only `web_wiki_items` and `web_wiki_revisions` and is
safe to repeat. It does not open/close connections, import content, register routes,
or commit a caller's transaction. Rows are isolated by domain within these tables.
There is no compatibility API, shared-table reader, or automatic migration.

`mount router ?options...?` registers fully qualified package handlers on an
existing `tpathexp` router and returns its configuration. It never opens sockets,
creates schema, imports content, commits transactions, or owns the router.
Mount during worker initialization, with specific prefixes before catch-all
routes. Destroy the router to release registrations; there is no unmount API.

| Option | Contract |
| --- | --- |
| `-store` | Required store from this package; connection remains caller-owned |
| `-prefix` | Default `/wiki`; canonical absolute slug path, or `/` |
| `-authorize` | Command prefix required with `-csrf` to enable editing |
| `-csrf` | Command prefix required with `-authorize` |
| `-navigation` | List of `{label /local-path}` links |
| `-widget-templates` | Dictionary of trusted template names and Jinja sources available to `wiki/page_maker`, including any partials they use |
| `-config` | Dict with optional `master_template`, `templates`, and boolean `wiki_allow_create` (default `false`), and boolean `wiki_show_revisions` (default `true`) |

Set `-config {wiki_show_revisions false}` to hide revision history on this mount’s page views. Edits still record revisions and check the expected revision when saving.

`create` accepts `-connection`, optional `-domain` and optional `-title`.
`master_template` overrides `page.html.jinja` for this mount's index, item and editor.
It provides `{% block body %}{% endblock %}` and should retain the package's CSS
links and conditional editor script. The template context includes `title`,
`brand`, `home`, `assets`, `navigation` and `editing`. Templates are trusted host
configuration, never request/Markdown data. Unknown config keys and invalid
templates fail before route registration. Other mounts keep their own defaults.

| Relative route | Method | Behavior |
| --- | --- | --- |
| `/` and the bare prefix | GET/HEAD | Wiki folder index |
| `/<path>` | GET/HEAD | Render an active item |
| `/_assets/<asset>` | GET/HEAD | Serve a package-owned allowlisted asset |
| `/_new` or `/_new/<parent>` | GET/HEAD | Authorized creation form; requires `wiki_allow_create true` |
| `/_new` or `/_new/<parent>` | POST | Authorized, CSRF-checked creation and 303 redirect |
| `/_edit/<path>` | GET/HEAD | Authorized editor form |
| `/_edit/<path>` | POST | Authorized, CSRF-checked revision save and 303 redirect |

Request handlers receive `request context params` and return dictionaries with
`statusCode`, `headers`, and `body`. The router handles HEAD bodies and 404/405.
The underscore route segments are reserved. Hosts retain the original request
fields, authentication context and headers during dispatch.

The creation form takes a permanent URL slug alongside the editable title. For a wiki mounted at `/wiki`, publishing slug `school` under the root gives the page URL `/wiki/school`. Title edits keep that address and its revision history.

Authorization callback: `callback request context action path` returns a boolean.
Action is `edit` or `save` for existing items, or `create` for both creation-form and creation-POST requests. For `create`, path identifies the existing parent folder; other actions identify the item. Paths are canonical and relative to the mount.
CSRF callback: `callback issue request context {}` returns a nonempty session token;
`callback verify request context submittedToken` returns a boolean. The host owns
identity, session/token generation, and login challenges. Callback errors propagate.
Denied authorization/CSRF returns 403; missing editor policy returns 404.

POST accepts URL-encoded `title`, `markdown`, `revision`, and `csrf`. Base64 Lambda
bodies are supported. Duplicate/missing fields, invalid encodings and oversized
content are rejected. Package errors use `{WEB WIKI <HTTP-status>}`; handlers
convert these to responses while unexpected errors propagate to the host.

Creation POST accepts URL-encoded `title`, `markdown`, and `csrf`. It has no revision field. A creation POST with `wiki_allow_create false` returns 403. The creation form returns 404 when creation is disabled or editor callbacks are absent. Supply `slug` to select the permanent URL segment, or omit it to derive the segment from the initial title. A duplicate URL returns 409. The new item and initial revision commit atomically.

## Properties from the host on each request

The optional `-context commandPrefix` callback receives `request context` and
returns a dictionary of **typed Jinja values**, using `tjson` notation (`S`,
`BOOL`, `N`, `L`, `M`). It runs once for each page request, including editor
pages, and does not run for assets. Its values override the package's template
values for that request only. This lets a host supply navigation, member details,
feature flags, or other properties without coupling the package to a host.

```tcl
proc site_properties {request context} {
    set signedIn [dict exists $context member]
    dict create show_edit_controls [list BOOL $signedIn] \
        site_name [list S {Our neighborhood}]
}
# Add this option to the mount call:
# -context ::site_properties
```

`show_edit_controls` defaults to `{BOOL 1}`. Set it to `{BOOL 0}` to hide the
add/edit links in the built-in templates. Links are generated only when
`-authorize` allows `edit` for the item or `create` for its parent. Creation also
requires `wiki_allow_create true`. The callback is evaluated on page views as well as
editor routes and should have no side effects. Visibility does not grant access:
authorization and CSRF are checked again on every editor request. Only trusted
host code may supply template properties; do not
merge arbitrary request fields into them. Invalid callback results are host
configuration errors and propagate to the host's error handler.

## Editor configuration

Set `wiki_include_editor=false` in `-config` to use a plain Markdown textarea on writing forms. The rich editor defaults to enabled. **Add files** works in either mode with a bound library. Set `wiki_allow_images=false` to hide **Insert image** and suppress inline Markdown images. The built-in renderer applies that image policy. A supplied Markdown callback still validates the submission.

In hosted apps, `[settings]` accepts those same switches. `wiki_master_template` names a file under the project’s `templates/` directory. A native Tcl mount takes the master’s Jinja source in `master_template`. Keep the `body` block and load editor assets only when `editing` is true.

## Editor colors

The editor supplies fallback colors for its border, background, text and focus
outline. Host HSL theme variables remain optional and override those defaults.
Visual and Markdown source modes share the same visible content-area styling.

## Shared image rendering

`-render-markdown` accepts a trusted command prefix taking Markdown and returning
safe HTML. The host can pass `::ttrek::web::static::wiki::render_content` bound to an
`image_store`, so editable pages use the same validated local/CDN image URLs as
static content. The callback also validates new and edited pages before saving.
Expected validation errors use `{WEB CONTENT status}`. The callback must render
raw HTML and unsafe URLs safely, as the default cmark-gfm renderer does.

## Editing permissions with ttrek-web-user

Bind `wiki.edit` to the authorization callback for creating and editing wiki
content. Sign-in alone and `forum.moderate` do not supply this grant.

```tcl
::ttrek::web::wiki::mount $router -store $contentStore \
    -authorize [list ::ttrek::web::user::authorize_permission $accountMount wiki.edit] \
    -csrf [list ::ttrek::web::user::csrf $accountMount] -config {wiki_allow_create true}
```

Assign the permission through ttrek-web-user's groups configuration and synchronize it
through the host's initialization or maintenance task. The package uses the same
authorizer for visible controls and server access checks, including submission
of an editor form opened before permission was revoked.

## Embed a wiki item

`wiki/view_item` takes the canonical path within the mounted wiki. Both
`guides/start-here` and `/guides/start-here` identify the same page. The
widget reads the active page in this mount's domain and renders its Markdown
with the mount's configured renderer. Headings in the Markdown are preserved.
Folders, missing pages and inactive pages produce an empty fragment.

```tcl
set plan [widget collect {wiki/view_item {path guides/start-here} intro}]
return [render guide.jinja {} -widgets $plan]
```

Each placement renders the page content and adds an edit link when the mount authorizes the current request to edit that path. The link opens the mounted editor for that page.

```jinja
{% include "widgets.jinja" %}
<aside>{{ widget("intro") }}</aside>
```

## List a wiki folder

Use `widget collect {wiki/view_folder {path guides} contents}` and place
`{{ widget("contents") }}` in a page that includes `widgets.jinja`.
Selecting `wiki/view_folder` without properties lists the root folder.
The widget lists every active immediate child, with folders first and titles
in alphabetical order within each group. Folder labels end in a slash.
Links use the wiki's mount prefix. A missing, inactive or empty folder, or a
path pointing to a page, produces no links.

## Lay out the sections of one page

Select `{wiki/page_maker {path /visit template venue.jinja} venue}` and place `{{ widget("venue") }}` in the host template. Hosted apps supply `templates/venue.jinja`. A native mount supplies the same name and source in `-widget-templates`.

```jinja
<aside>{{ widget_data.opening_hours | safe }}</aside>
<section>{{ widget_data.schedule | safe }}</section>
```

Each Markdown heading starts a section. For example, `## Opening Hours` becomes `opening_hours`. Section fields contain the mount-rendered HTML after the heading and before the next heading. Duplicate normalized headings append to the same field. The template supplies its own headings, classes and CSS. Folders and missing or inactive pages yield an empty fragment.

## Files in the editor

Pass a mounted `ttrek-web-files` service as `-files` to show its Jinja picker in the editor. Mount the file routes first, on the same database connection as the content store. Give each content instance its own files scope. Saving checks ownership and records the selected attachment in the revision transaction. To allow readers of published pages to open attachments, pass `-read-authorize [list ::ttrek::web::wiki::published_file $contentStore $fileStore]` when mounting files. The private file library still requires sign-in.

The edit form can detach one existing file by sending its ID in
`remove_attachment`. Saving removes that page's link in the same transaction as
the revision. The owner keeps the original, and other published pages retain
their own attachments.

Use **Insert image** in the visual editor to browse the library, reuse an image
attached to the page, or upload a new one. Confirm the image and its alt text
to insert it at the cursor. Click an embedded image to replace it, edit its alt
text, or remove it from the document. Published pages list all linked files in
**Attachments** near the title.

## Generated app handlers

Read the package’s command signatures, permissions, and examples in the [handler command reference](docs/ttrek-web-wiki.md).
