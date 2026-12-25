# Register this mount's manifest routes on the supplied router.
proc ::ttrek::web::wiki::mount {router context} {
    set options [::ttrek::web::core::mount_options $context]
    if {![dict exists $options -store] && [dict exists $context platform contentStore]} {
        dict set options -store [{*}[dict get $context platform contentStore] [dict get $context project] [dict get $context provider]]
    }
    if {[dict exists $context dependencies ttrek-web-user]} {
        set auth [dict get $context dependencies ttrek-web-user]
        dict set options -reader [list ::ttrek::web::user::current_user $auth]
        if {![dict exists $options -authorize]} {
            dict set options -authorize [list ::ttrek::web::user::authorize_permission $auth wiki.edit]
        }
        if {![dict exists $options -csrf]} {dict set options -csrf [list ::ttrek::web::user::csrf $auth]}
    }
    if {[dict exists $options -config]} {dict unset options -config content_dir}
    init_templates
    set config [::ttrek::web::core::options [dict create -store {} -prefix /wiki -reader {} -authorize {} -csrf {} -navigation {} -context {} -layout-context {} -render-markdown {} -files {} -config {}] {*}$options]
    set settings [::ttrek::web::core::options {
        master_template {} templates {} public true wiki_allow_create false wiki_show_revisions true
        wiki_include_editor true wiki_allow_images true
    } {*}[dict get $config -config]]
    foreach key {public wiki_allow_create wiki_show_revisions wiki_include_editor wiki_allow_images} {
        if {![string is boolean -strict [dict get $settings $key]]} {error "$key must be a boolean"}
        dict set settings $key [expr {!![dict get $settings $key]}]
    }
    dict set config -config $settings
    set available [page_templates $config]
    dict for {name text} $available {
        ::jinja2::validate $text -templates $available -path $name
    }
    set store [dict get $config -store]
    if {$store eq {} || [dict get $store kind] ne "wiki"} {error "-store must be a wiki store"}
    set prefix [string trimright [dict get $config -prefix] /]
    if {$prefix ne {}} {canonical_path $prefix}
    dict set config -prefix $prefix
    if {([dict get $config -authorize] eq {}) != ([dict get $config -csrf] eq {})} {
        error "editing requires both -authorize and -csrf command prefixes"
    }
    if {[dict get $config -files] ne {}} {
        package require ttrek-web-files 0.2.5
        set files [dict get $config -files]
        if {[dict get $files -store -connection] ne [dict get $store -connection]} {
            error "content and attachments must share the same database connection"
        }
        if {[dict get $files -public] != [dict get $settings public]} {
            error "Content and files must have the same read access"
        }
        set filePath [dict get $files -prefix]
        if {[string first "$prefix/" $filePath] == 0} {
            set reserved [string range $filePath [string length $prefix] end]
            set existing [execute $store [path_filter [db_select web_wiki_items -columns path] $reserved]]
            if {[llength [dict get $existing rows]]} {error "files mount overlaps existing content at $reserved"}
            dict set config -reserved-path $reserved
        }
    }
    foreach link [dict get $config -navigation] {
        if {[llength $link] != 2 || ![regexp {^/[^\r\n]*$} [lindex $link 1]] ||
            [string match {//*} [lindex $link 1]]} {error "navigation entries must be {label /local-path}"}
    }
    set manifest [::ttrek::web::core::manifest ttrek-web-wiki]
    set plan [::ttrek::web::core::route_plan $manifest $prefix $config $settings]
    ::ttrek::web::core::install_component_routes $router
    ::ttrek::web::core::install $router $plan
    return [dict create service $config connection [dict get $store -connection] templates $available \
        member [dict create prefix $prefix request_service [list ::ttrek::web::wiki::member_wiki $config]]]
}

proc ::ttrek::web::wiki::file_policy {openStore project provider auth files} {
    set content [{*}$openStore $project $provider]
    return [list ::ttrek::web::wiki::published_file $content $files]
}

proc ::ttrek::web::wiki::provision {openStore app project provider} {
    set store [{*}$openStore $project $provider]
    ::ttrek::web::wiki::ensure_root $store
    set directory [file join [dict get $app root] [dict get $app manifest mountSettings $provider content_dir]]
    if {[file isdirectory $directory]} {return [list ::ttrek::web::wiki::sync $store $directory]}
    return {}
}
