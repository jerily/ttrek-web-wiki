namespace eval ::ttrek::web::wiki {
    variable templates {}
}

proc ::ttrek::web::wiki::init_templates {} {
    variable root
    variable templates
    if {[dict size $templates]} {return}
    set loaded [::ttrek::web::core::widget_templates]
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
    if {![can_read $config $request $context]} {return [text_fields {markdown_html {} edit_url {} title {}}]}
    set path [widget_path [dict get $properties path]]
    set item [widget_item $config $path]
    if {$item eq {}} {return [text_fields {markdown_html {} edit_url {} title {}}]}
    dict merge [::ttrek::web::i18n::package_fields ttrek-web-wiki wiki_ui $context] [text_fields [dict create markdown_html [render_markdown $config [dict get $item markdown]] \
        edit_url [authorized_edit_url $config $request $context $path] title [dict get $item title]]]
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
    if {![can_read $config $request $context]} {return [dict create entries [rows_field {}]]}
    dict create entries [folder_entries $config [widget_path [dict get $properties path]]]
}

# Host configuration is local to a mount; package defaults remain unchanged.
proc ::ttrek::web::wiki::page_templates {{config {-config {templates {} master_template {}}}} {extraTemplates {}}} {
    variable templates
    init_templates
    set settings [dict get $config -config]
    set available [dict merge $templates [dict get $settings templates] $extraTemplates]
    if {[dict get $settings master_template] ne {}} {
        dict set available layout-page.html.jinja [dict get $settings master_template]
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
    set context [dict merge $context $fields [::ttrek::web::i18n::package_fields ttrek-web-wiki wiki_ui [dict getdef $config -request-context {}]]]
    if {$name eq "edit.html.jinja"} {
        set copy [::ttrek::web::i18n::labels ttrek-web-wiki wiki_ui [dict getdef $config -request-context {}]]
        if {[lindex [dict get $context creating] 1]} {
            dict set context title [dict get $copy new_page]
        } else {
            set title [lindex [dict get $fields item_title] 1]
            dict set context title [list S [string map [list %title% $title] [lindex [dict get $copy edit_title] 1]]]
        }
    }
    if {[dict exists $config -template_context]} {
        set context [dict merge $context [dict get $config -template_context]]
    }
    # Extra templates come from the trusted host, never a request or content row.
    foreach key {image_picker attachment_picker} {
        if {[dict exists $context $key]} {
            ::ttrek::web::core::place_widget context $key [lindex [dict get $context $key] 1]
            dict unset context $key
        }
    }
    set context [::ttrek::web::core::layout_fields $context [dict getdef $config -layout-context {}]]
    set context [::ttrek::web::core::page_layout $context [dict getdef $config -request-context {}]]
    if {[lindex [dict get $context editing] 1]} {
        set context [::ttrek::web::core::page_bundle $context markdown-editor]
    }
    set available [page_templates $config $extraTemplates]
    ::jinja2::render [dict get $available $name] \
        [::tjson::typed_to_json [list M [::ttrek::web::core::browser_fields $context]]] -templates $available -path $name
}
