namespace eval ::ttrek::web::wiki {}

proc ::ttrek::web::wiki::safe_interp_wiki {prefix member services operation instance args} {
    if {![dict exists $services $instance]} {throw {TTREK DATA 404} "Unknown wiki instance."}
    switch -- $operation {
        list {
            if {[llength $args] ni {1 2}} {throw {TTREK DATA 422} "Expected a folder path and optional page."}
            if {[llength $args] == 1} {lappend args 1}
            set page [lindex $args 1]
            if {![string is integer -strict $page] || $page < 1 || $page > 10000} {throw {TTREK DATA 422} "Invalid folder page."}
        }
        get {if {[llength $args] != 1} {throw {TTREK DATA 422} "Expected a content path."}}
        get_edit_url {
            if {[llength $args] != 1 && !([llength $args] == 2 && [lindex $args 1] eq "-sections")
                && !([llength $args] == 3 && [lindex $args 1] eq "-section" && [regexp {^[[:alnum:]_]+$} [lindex $args 2]])} {
                throw {TTREK DATA 422} "Expected path ?-sections | -section key?."
            }
        }
        create - edit {
            if {$member eq {}} {throw {TTREK DATA 403} "Sign in to edit content."}
            if {[llength $args] != 2} {throw {TTREK DATA 422} "Expected a path and editor fields."}
            set fields [lindex $args 1]
            foreach key [expr {$operation eq "edit" ? {title markdown revision csrf} : {title markdown csrf}}] {
                if {![dict exists $fields $key]} {throw {TTREK DATA 422} "Missing editor field: $key"}
            }
        }
        default {throw {TTREK DATA 422} "Unknown wiki operation."}
    }
    tailcall {*}[dict get $services $instance] $operation {*}$args
}

# Hosts bind the prepared mount and the original HTTP request before exposing this service.
proc ::ttrek::web::wiki::member_wiki {config request context writable operation args} {
    set store [dict get $config -store]
    try {
        switch -- $operation {
            list {return [children $store [lindex $args 0] {child.path, child.title, child.item_type, child.revision} [lindex $args 1]]}
            get {
                set row [load $store [lindex $args 0]]
                return [dict filter $row key path parent_path item_type title markdown revision updated_at]
            }
            get_edit_url {
                set path [canonical_path [lindex $args 0]]
                set url [authorized_edit_url $config $request $context $path]
                if {$url eq {} || [widget_item $config $path] eq {}} {return {}}
                switch -- [lindex $args 1] {
                    -sections {append url ?sections=1}
                    -section {
                        package require http
                        append url ?[::http::formatQuery section [lindex $args 2]]
                    }
                }
                return $url
            }
            create - edit {
                if {!$writable} {throw {TTREK DATA 403} "A writable member request is required."}
                lassign $args path fields
                canonical_path $path
                set request [::ttrek::web::core::handler_form $request $fields]
                if {$operation eq "create"} {
                    set result [new $config $request $context $path]
                } else {
                    set result [edit $config [dict remove $request queryString queryStringParameters] $context $path]
                }
                return [dict get $result headers location]
            }
        }
    } trap {WEB} {message options} {
        throw [list TTREK DATA [lindex [dict get $options -errorcode] 2]] $message
    }
}

proc ::ttrek::web::wiki::safe_interp_wiki_sample {prefix writable operation args} {
    switch -- $operation {
        get_edit_url {return {}}
        list {return {}}
        get {return [dict create path [lindex $args 0] parent_path / item_type page title Sample markdown Sample revision 1 updated_at {}]}
        default {
            if {!$writable} {throw {TTREK DATA 403} "A writable member request is required."}
            set path [lindex $args 0]
            if {$operation eq "create" && [dict exists [lindex $args 1] slug]} {
                set path "[string trimright $path /]/[dict get [lindex $args 1] slug]"
            }
            return "[string trimright $prefix /]$path"
        }
    }
}
package provide ttrek-web-wiki::handler 1.1
