proc ::ttrek::web::wiki::response {status body {type {text/html; charset=utf-8}}} {
    dict create statusCode $status body $body headers [dict create \
        content-type $type x-content-type-options nosniff cache-control no-store \
        content-security-policy {default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' https: data:; base-uri 'none'; form-action 'self'; frame-ancestors 'none'}]
}

proc ::ttrek::web::wiki::url {config path} {
    set prefix [dict get $config -prefix]
    if {$path eq "/"} {return [expr {$prefix eq {} ? "/" : $prefix}]}
    return $prefix$path
}

proc ::ttrek::web::wiki::decode {value {form 0}} {
    if {$form} {set value [string map {+ { }} $value]}
    set bytes {}
    for {set i 0} {$i < [string length $value]} {incr i} {
        set character [string index $value $i]
        if {$character eq "%"} {
            set hex [string range $value [expr {$i + 1}] [expr {$i + 2}]]
            if {![regexp {^[0-9a-fA-F]{2}$} $hex]} {fail 400 "invalid percent encoding"}
            append bytes [binary format H2 $hex]
            incr i 2
        } else {append bytes [encoding convertto utf-8 $character]}
    }
    if {[catch {encoding convertfrom utf-8 $bytes} result]} {fail 400 "invalid UTF-8 in request"}
    if {[encoding convertto utf-8 $result] ne $bytes || [string first \x00 $result] >= 0} {
        fail 400 "invalid UTF-8 or NUL in request"
    }
    return $result
}

proc ::ttrek::web::wiki::request_path {params} {
    if {![dict exists $params path]} {return /}
    set path [string trimright /[decode [dict get $params path]] /]
    if {$path eq {}} {return /}
    # Do not turn traversal, encoded slashes or punctuation into valid identifiers.
    if {[regexp -nocase {%2f|%5c} [dict get $params path]]} {fail 400 "encoded path separators are not accepted"}
    set path [string tolower $path]
    regsub -all { +} $path - path
    return [canonical_path $path]
}

proc ::ttrek::web::wiki::header {request name} {
    if {[dict exists $request headers]} {
        dict for {key value} [dict get $request headers] {
            if {[string equal -nocase $key $name]} {return $value}
        }
    }
    return {}
}

# Decode editor form fields strictly, then validate them against the action's OpenAPI schema.
proc ::ttrek::web::wiki::form {request operation {sectionItem {}} {selector {}} {verify {}}} {
    variable root
    variable editorValidators
    if {[string tolower [string trim [lindex [split [header $request content-type] {;}] 0]]] ne \
        "application/x-www-form-urlencoded"} {fail 415 "expected URL-encoded form data"}
    if {![dict exists $request body]} {fail 400 "missing form body"}
    set body [dict get $request body]
    if {[string length [encoding convertto utf-8 $body]] > 4194304} {fail 413 "form exceeds size limit"}
    if {[dict exists $request isBase64Encoded] && [dict get $request isBase64Encoded]} {
        if {[catch {binary decode base64 -strict $body} body]} {fail 400 "invalid base64 body"}
    }
    set fields {}
    foreach pair [split $body &] {
        set equals [string first = $pair]
        if {$equals < 0} {fail 400 "invalid form field"}
        set key [decode [string range $pair 0 [expr {$equals - 1}]] 1]
        set value [decode [string range $pair [expr {$equals + 1}] end] 1]
        if {[dict exists $fields $key]} {fail 400 "duplicate form field"}
        dict set fields $key $value
    }
    if {$verify ne {}} {
        if {![dict exists $fields csrf]} {fail 400 "Missing CSRF token"}
        if {![{*}$verify [dict get $fields csrf]]} {fail 403 "invalid CSRF token"}
    }
    if {$selector ne {}} {
        if {[dict exists $fields markdown] || [dict exists $fields title]} {fail 400 "Unexpected full-page fields"}
        if {![dict exists $fields revision]} {fail 400 "Missing revision"}
        if {[dict get $fields revision] ne [dict get $sectionItem revision]} {fail 409 "page changed; reload before saving"}
        set parts [dict filter $fields key section_*]
        set fields [dict remove $fields {*}[dict keys $parts]]
        dict set fields title [dict get $sectionItem title]
        dict set fields markdown [merge_sections [dict get $sectionItem markdown] $selector $parts]
    }
    if {![info exists editorValidators($operation)]} {
        set schema [read_file [file join $root schemas $operation.json]]
        set editorValidators($operation) [::topenapi::compile $schema]
    }
    dict set request httpMethod [dict get $request method]
    try {
        set normalized [::topenapi::from_twebserver $request [dict create fields $fields]]
    } trap {TOPENAPI REQUEST} {} {
        fail 400 "Invalid form request"
    }
    set result [$editorValidators($operation) validate $normalized]
    if {![dict get $result valid]} {fail 400 "Missing or invalid editor form fields"}
    return $fields
}

proc ::ttrek::web::wiki::asset {params} {
    variable root
    set name [dict get $params asset]
    set types {style.css text/css editor.css text/css markdown-editor.bundle.js text/javascript}
    if {![dict exists $types $name]} {fail 404 "asset not found"}
    set result [response 200 [read_file [file join $root assets $name] 2097152] \
        "[dict get $types $name]; charset=utf-8"]
    dict set result headers cache-control {public, max-age=3600}
    return $result
}

# Render an active folder or page with its published attachments.
proc ::ttrek::web::wiki::view {config request context path} {
    set store [dict get $config -store]
    set item [load $store $path]
    set title [dict get $item title]
    if {[dict get $item item_type] eq "folder"} {
        set fields [text_fields [dict create title $title create_url [authorized_create_url $config $request $context $path]]]
        dict set fields entries [folder_entries $config $path]
        set html [render_page $config index.html.jinja $fields]
    } else {
        set revisions {}
        if {[dict get $config -config wiki_show_revisions]} {
            foreach revision [history $store $path] {
                lappend revisions [dict create number [dict get $revision revision] \
                    created_at [dict get $revision created_at]]
            }
        }
        set markdownHtml [render_markdown $config [dict get $item markdown]]
        # The template renders the saved title; omit the Markdown's leading title.
        regsub {^<h1>.*?</h1>\n} $markdownHtml {} markdownHtml
        set fields [text_fields [dict create title $title \
            parent [url $config [dict get $item parent_path]] edit_url [authorized_edit_url $config $request $context $path] \
            create_url [authorized_create_url $config $request $context [dict get $item parent_path]] \
            markdown_html $markdownHtml \
            date {}]]
        if {[dict get $config -files] ne {}} {
            dict set fields attachments [attachment_rows [dict get $config -files] $path]
        }
        dict set fields revisions [rows_field $revisions]
        set html [render_page $config item.html.jinja $fields]
    }
    response 200 $html
}

proc ::ttrek::web::wiki::create_url {config parent} {
    if {[dict get $config -authorize] eq {} || ![dict get $config -config wiki_allow_create]} {return {}}
    return [dict get $config -prefix]/_new[string trimright $parent /]
}

# Use the same policy for links and editor routes. Missing policy denies access.
proc ::ttrek::web::wiki::authorized {config request context action path} {
    set callback [dict get $config -authorize]
    expr {$callback ne {} && [{*}$callback $request $context $action $path]}
}
proc ::ttrek::web::wiki::authorized_edit_url {config request context path} {
    if {[authorized $config $request $context edit $path]} {
        return [dict get $config -prefix]/_edit$path
    }
    return {}
}

proc ::ttrek::web::wiki::authorized_create_url {config request context parent} {
    set url [create_url $config $parent]
    if {$url ne {} && [authorized $config $request $context create $parent]} {return $url}
    return {}
}

# Authorize and publish a new item with its selected attachment.
proc ::ttrek::web::wiki::new {config request context parent} {
    if {[dict get $request method] eq "POST" && ![dict get $config -config wiki_allow_create]} {
        fail 403 "Wiki page creation is disabled on this mount (wiki_allow_create is false)."
    }
    if {[create_url $config $parent] eq {}} {fail 404 "creation is disabled"}
    if {![authorized $config $request $context create $parent]} {fail 403 "creation is not authorized"}
    set csrf [dict get $config -csrf]
    set store [dict get $config -store]
    if {[dict get $request method] eq "POST"} {
        set fields [form $request new]
        if {![{*}$csrf verify $request $context [dict get $fields csrf]]} {fail 403 "invalid CSRF token"}
        render_markdown $config [dict get $fields markdown]
        db_transaction [dict get $store -connection] {
            set pageSlug {}
            if {[dict exists $fields slug]} {set pageSlug [dict get $fields slug]}
            set item [add $store $parent [dict get $fields title] [dict get $fields markdown] $pageSlug]
            set path [dict get $item path]
            if {[dict exists $config -reserved-path] && $path eq [dict get $config -reserved-path]} {
                fail 409 "This path is reserved for the files library"
            }
            attach_selection $config $fields $request $context $path
        }
        set result [response 303 {}]
        dict set result headers location [url $config [dict get $item path]]
        return $result
    }
    if {[dict get [load $store $parent] item_type] ne "folder"} {fail 400 "parent must be a folder"}
    set token [{*}$csrf issue $request $context {}]
    if {$token eq {}} {error "CSRF callback returned an empty token"}
    set fields [text_fields [dict create title {New page} item_title {} \
        markdown {} csrf $token cancel [url $config $parent]]]
    set fields [dict merge $fields [editor_file_fields $config $request $context]]
    dict set fields editing [list BOOL [dict get $config -config wiki_include_editor]]
    dict set fields creating {BOOL 1}
    response 200 [render_page $config edit.html.jinja $fields]
}

# The host can supply either a raw query string or decoded gateway parameters.
proc ::ttrek::web::wiki::edit_selector {request} {
    set query {}
    if {[dict exists $request queryString] && [dict get $request queryString] ne {}} {
        foreach pair [split [dict get $request queryString] &] {
            set at [string first = $pair]
            if {$at < 0} continue
            set key [string range $pair 0 $at-1]
            if {$key ni {sections section}} continue
            if {[dict exists $query $key]} {fail 400 "Duplicate section selector"}
            dict set query $key [decode [string range $pair $at+1 end] 1]
        }
    } elseif {[dict exists $request queryStringParameters]} {
        set query [dict get $request queryStringParameters]
    }
    if {[dict exists $query section]} {
        set key [dict get $query section]
        if {[dict exists $query sections] || ![regexp {^[[:alnum:]_]+$} $key]} {fail 400 "Invalid section selector"}
        return $key
    }
    if {[dict exists $query sections]} {
        if {[dict get $query sections] ne "1"} {fail 400 "Expected sections=1"}
        return *
    }
    return {}
}

# Edit a page and commit its attachment together with the revision.
proc ::ttrek::web::wiki::edit {config request context path} {
    set authorize [dict get $config -authorize]
    set csrf [dict get $config -csrf]
    if {$authorize eq {}} {fail 404 "editing is disabled"}
    set action [expr {[dict get $request method] eq "POST" ? "save" : "edit"}]
    if {![authorized $config $request $context $action $path]} {fail 403 "editing is not authorized"}
    set store [dict get $config -store]
    set selector [edit_selector $request]
    set item [load $store $path]
    if {[dict get $item item_type] ne "page"} {fail 400 "only pages can be edited"}
    if {$action eq "save"} {
        set fields [form $request edit $item $selector [list {*}$csrf verify $request $context]]
        render_markdown $config [dict get $fields markdown]
        db_transaction [dict get $store -connection] {
            save $store $path [dict get $fields title] [dict get $fields markdown] [dict get $fields revision]
            attach_selection $config $fields $request $context $path
            if {[dict exists $fields remove_attachment] && [dict get $fields remove_attachment] ne {}} {
                set files [dict get $config -files]
                if {$files eq {}} {fail 400 "Attachments are unavailable"}
                set id [dict get $fields remove_attachment]
                if {[dict exists $fields attachment] && $id in [split [dict get $fields attachment] ,]} {
                    fail 400 "Choose different files to attach and remove"
                }
                ::ttrek::web::files::detach [dict get $files -store] $id $path
            }
        }
        set result [response 303 {}]
        dict set result headers location [url $config $path]
        return $result
    }
    set token [{*}$csrf issue $request $context {}]
    if {$token eq {}} {error "CSRF callback returned an empty token"}
    set title "Edit [dict get $item title]"
    set fields [text_fields [dict create title $title item_title [dict get $item title] \
        markdown [dict get $item markdown] csrf $token revision [dict get $item revision] \
        cancel [url $config $path]]]
    set fields [dict merge $fields [editor_file_fields $config $request $context]]
    if {$selector ne {}} {
        set sections [section_fields [dict get $item markdown] $selector]
        dict set fields structured {BOOL 1}
        dict set fields sections [rows_field $sections]
        dict set fields full_edit_url [list S [authorized_edit_url $config $request $context $path]]
    }
    if {[dict get $config -files] ne {}} {
        dict set fields attachments [attachment_rows [dict get $config -files] $path]
    }
    dict set fields editing [list BOOL [dict get $config -config wiki_include_editor]]
    response 200 [render_page $config edit.html.jinja $fields]
}

# Route content requests and translate expected validation and access errors.
proc ::ttrek::web::wiki::dispatch {config action request context params} {
    try {
        # Evaluate trusted host properties once per request, keeping mounts isolated.
        set callback [dict get $config -context]
        if {$action ne "asset" && $callback ne {}} {
            set properties [{*}$callback $request $context]
            ::tjson::typed_to_json [list M $properties]
            if {[dict exists $properties show_edit_controls] &&
                ([lindex [dict get $properties show_edit_controls] 0] ne "BOOL" ||
                 ![string is boolean -strict [lindex [dict get $properties show_edit_controls] 1]])} {
                error "show_edit_controls must be a typed BOOL"
            }
            dict set config -template_context $properties
        }
        switch -- $action {
            asset {return [asset $params]}
            view {return [view $config $request $context [request_path $params]]}
            new {return [new $config $request $context [request_path $params]]}
            edit {return [edit $config $request $context [request_path $params]]}
        }
    } trap {WEB FILES} {message options} {
        return [response [lindex [dict get $options -errorcode] 2] "$message\n" {text/plain; charset=utf-8}]
    } trap {WEB CONTENT} {message options} {
        return [response [lindex [dict get $options -errorcode] 2] "$message\n" {text/plain; charset=utf-8}]
    } trap {WEB WIKI} {message options} {
        return [response [lindex [dict get $options -errorcode] 2] "$message\n" {text/plain; charset=utf-8}]
    }
}

# Hosts can share an image-aware safe Markdown renderer across packages.
proc ::ttrek::web::wiki::render_markdown {config markdown} {
    set command [dict get $config -render-markdown]
    set images [dict get $config -config wiki_allow_images]
    if {$command ne {}} {
        set html [{*}$command $markdown]
        if {$images} {return $html}
    }
    return [::cmark_gfm::render_gfm_html $markdown -images [expr {$images ? "on" : "off"}]]
}

# Render both controls against the same mount. The ordinary picker owns the form field.
proc ::ttrek::web::wiki::editor_file_fields {config request context} {
    set files [dict get $config -files]
    if {$files eq {}} {return {}}
    set fields [dict create attachment_picker [list S [::ttrek::web::files::picker_html $files \
        {mode both visibility public multiple true name attachment} $request $context]]]
    if {[dict get $config -config wiki_include_editor] && [dict get $config -config wiki_allow_images]
            && [llength [info commands ::ttrek::web::files::image_picker_html]]} {
        dict set fields image_picker [list S [::ttrek::web::files::image_picker_html $files \
            {editor true visibility public} $request $context]]
    }
    return $fields
}

# Prepare this page's attachment links and IDs for the reader and editor templates.
proc ::ttrek::web::wiki::attachment_rows {files path} {
    set links {}
    foreach file [::ttrek::web::files::attachments [dict get $files -store] $path] {
        set id [dict get $file id]
        lappend links [dict create id $id name [dict get $file filename] mime [dict get $file mime] \
            url "[dict get $files -prefix]/read/$id" image [::ttrek::web::files::resizable [dict get $file mime]]]
    }
    return [rows_field $links]
}

# Attach the signed-in editor's selected file to this content path.
proc ::ttrek::web::wiki::attach_selection {config fields request context path} {
    if {![dict exists $fields attachment] || [dict get $fields attachment] eq {}} {return}
    set files [dict get $config -files]
    if {$files eq {}} {fail 400 "Attachments are unavailable"}
    foreach id [split [dict get $fields attachment] ,] {
        ::ttrek::web::files::attach_selected $files $request $context $id $path
    }
}

# Allow a file read when its attachment points to an active published page.
proc ::ttrek::web::wiki::published_file {store files file request context} {
    foreach path [::ttrek::web::files::targets $files [dict get $file id]] {
        try {
            if {[dict get [load $store $path] item_type] eq "page"} {return 1}
        } trap {WEB WIKI 404} {} {continue}
    }
    return 0
}
