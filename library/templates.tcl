namespace eval ::ttrek::web::wiki {
    variable templates {}
}

proc ::ttrek::web::wiki::init_templates {} {
    variable root
    variable templates
    if {[dict size $templates]} {return}
    set loaded {}
    foreach filename [glob -directory [file join $root templates] *.html.jinja] {
        dict set loaded [file tail $filename] [read_file $filename]
    }
    dict for {name text} $loaded {
        ::jinja2::validate $text -templates $loaded -path $name
    }
    set templates $loaded
}

# All text is explicitly typed; arrays and booleans are never inferred from strings.
proc ::ttrek::web::wiki::text_fields {dictionary} {
    set fields {}
    dict for {key value} $dictionary {dict set fields $key [list S $value]}
    return $fields
}

proc ::ttrek::web::wiki::rows_field {rows} {
    set values {}
    foreach row $rows {lappend values [list M [text_fields $row]]}
    return [list L $values]
}

proc ::ttrek::web::wiki::widget_item {config path} {
    set query [path_filter [db_select web_wiki_items -columns {title markdown}] $path]
    set query [db_where $query -expr {active = TRUE AND item_type = 'page'}]
    lindex [dict get [execute [dict get $config -store] [db_limit $query 1]] rows] 0
}

proc ::ttrek::web::wiki::view_item {config properties request context} {
    set path [widget_path [dict get $properties path]]
    set item [widget_item $config $path]
    if {$item eq {}} {return [text_fields {markdown_html {} edit_url {} title {}}]}
    text_fields [dict create markdown_html [render_markdown $config [dict get $item markdown]] \
        edit_url [authorized_edit_url $config $request $context $path] title [dict get $item title]]
}

# Split the rendered document so references, tables and code blocks keep their Markdown semantics.
proc ::ttrek::web::wiki::page_sections {html} {
    package require tdom 0.9.6
    set document [dom parse -html -keepEmpties "<div>$html</div>"]
    try {
        set sections {}
        set headings [$document selectNodes {//*[self::h1 or self::h2 or self::h3 or self::h4 or self::h5 or self::h6][not(ancestor::blockquote or ancestor::li)]}]
        foreach heading $headings {
            set key [string trim [regsub -all {[^[:alnum:]]+} [string tolower [$heading asText]] _] _]
            if {$key eq {}} continue
            set body {}
            for {set node [$heading nextSibling]} {$node ne {}} {set node [$node nextSibling]} {
                if {[$node nodeName] in {h1 h2 h3 h4 h5 h6}} break
                append body [$node asHTML]
            }
            dict append sections $key [string trim $body]
        }
        return [text_fields $sections]
    } finally {$document delete}
}

proc ::ttrek::web::wiki::page_maker {config properties request context} {
    set name [dict get $properties template]
    set templates [dict get $config -widget-templates]
    if {![dict exists $templates $name]} {error "Unknown wiki/page_maker template: $name"}
    set item [widget_item $config [widget_path [dict get $properties path]]]
    if {$item eq {}} {return [text_fields {html {}}]}
    set sections [page_sections [render_markdown $config [dict get $item markdown]]]
    set json [::tjson::typed_to_json [list M [dict create widget_data [list M $sections]]]]
    text_fields [dict create html [::jinja2::render [dict get $templates $name] $json -templates $templates -path $name]]
}

proc ::ttrek::web::wiki::folder_entries {config path} {
    set rows {}
    foreach entry [children [dict get $config -store] $path {child.path, child.title, child.item_type}] {
        lappend rows [dict create url [url $config [dict get $entry path]] \
            title [dict get $entry title] kind [dict get $entry item_type] date {}]
    }
    rows_field $rows
}

proc ::ttrek::web::wiki::view_folder {config properties request context} {
    dict create entries [folder_entries $config [widget_path [dict get $properties path]]]
}

# Host configuration is local to a mount; package defaults remain unchanged.
proc ::ttrek::web::wiki::page_templates {{config {-config {templates {} master_template {}}}} {extraTemplates {}}} {
    variable templates
    init_templates
    set settings [dict get $config -config]
    set available [dict merge $templates [dict get $settings templates] $extraTemplates]
    if {[dict get $settings master_template] ne {}} {
        dict set available page.html.jinja [dict get $settings master_template]
    }
    return $available
}

proc ::ttrek::web::wiki::render_page {config name fields {extraTemplates {}}} {
    variable templates
    init_templates
    set navigation {}
    foreach link [dict get $config -navigation] {
        lassign $link label href
        lappend navigation [dict create label $label href $href]
    }
    set context [text_fields [dict create brand [dict get $config -store -title] \
        home [url $config /] assets [dict get $config -prefix]/_assets]]
    dict set context navigation [rows_field $navigation]
    dict set context editing {BOOL 0}
    dict set context allow_images [list BOOL [dict get $config -config wiki_allow_images]]
    dict set context creating {BOOL 0}
    dict set context show_edit_controls {BOOL 1}
    dict set context create_url {S {}}
    set context [dict merge $context $fields]
    if {[dict exists $config -template_context]} {
        set context [dict merge $context [dict get $config -template_context]]
    }
    # Extra templates come from the trusted host, never a request or content row.
    set available [page_templates $config $extraTemplates]
    ::jinja2::render [dict get $available $name] \
        [::tjson::typed_to_json [list M $context]] -templates $available -path $name
}
