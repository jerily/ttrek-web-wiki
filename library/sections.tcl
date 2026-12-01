# The widget and edit links use the same normalized visible heading text.
proc ::ttrek::web::wiki::heading_key {text} {
    string trim [regsub -all {[^[:alnum:]]+} [string tolower $text] _] _
}

# Locate top-level headings with the same GFM parser that renders the page.
# Offsets delimit original Markdown, including whitespace and reference definitions.
proc ::ttrek::web::wiki::source_sections {markdown} {
    package require tdom
    set lines [split $markdown "\n"]
    set offsets {0}
    set offset 0
    foreach line $lines {
        incr offset [expr {[string length $line]+1}]
        lappend offsets $offset
    }
    set html [::cmark_gfm::render_gfm_html $markdown -sourcepos true]
    set doc [dom parse -html -keepEmpties "<div>$html</div>"]
    try {
        set sections {}
        foreach h [$doc selectNodes {//div/*[self::h1 or self::h2 or self::h3 or self::h4 or self::h5 or self::h6]}] {
            ::scan [$h getAttribute data-sourcepos] {%d:%d-%d:%d} start col end lastCol
            set first [expr {$start-1}]
            # cmark-gfm may count the following line in a Setext heading's end position.
            if {![regexp {^ {0,3}#{1,6}([ \t]|$)} [lindex $lines $first]]} {
                set end $start
                while {$end < [llength $lines] && ![regexp {^ {0,3}(=+|-+)[ \t]*$} [lindex $lines $end]]} {incr end}
                incr end
            }
            set label [$h asText]
            lappend sections [dict create label $label key [heading_key $label] start [lindex $offsets $first] \
                bodyStart [expr {min([string length $markdown], [lindex $offsets $end])}]]
        }
        return $sections
    } finally {$doc delete}
}

proc ::ttrek::web::wiki::section_fields {markdown selector} {
    set sections [source_sections $markdown]
    set fields {}
    set index 0
    foreach section $sections {
        set next [lindex $sections [incr index]]
        set stop [expr {$next eq {} ? [string length $markdown] : [dict get $next start]}]
        if {$selector ne "*" && $selector ne [dict get $section key]} continue
        dict set section name section_$index
        dict set section stop $stop
        dict set section body [string range $markdown [dict get $section bodyStart] $stop-1]
        lappend fields $section
    }
    if {$selector ne "*" && ![llength $fields]} {fail 404 "Section not found"}
    if {$selector ne "*" && [llength $fields] > 1} {fail 409 "Several headings share this key; open the sections editor"}
    return $fields
}

# Reuse untouched source verbatim, including the preamble and unselected sections.
proc ::ttrek::web::wiki::merge_sections {markdown selector submitted} {
    set result {}
    set offset 0
    foreach section [section_fields $markdown $selector] {
        dict with section {}
        if {![dict exists $submitted $name]} {fail 400 "Missing section: $label"}
        set replacement [string map [list "\r\n" "\n" "\r" "\n"] [dict get $submitted $name]]
        dict unset submitted $name
        append result [string range $markdown $offset $bodyStart-1]
        if {$replacement ne {} && $bodyStart > 0 && [string index $markdown $bodyStart-1] ne "\n"} {append result "\n"}
        append result $replacement
        if {$stop < [string length $markdown] && $replacement ne {} && $replacement ne $body} {
            if {[string index $result end] ne "\n"} {append result "\n"}
            # A Setext title continues the preceding paragraph unless separated by a blank line.
            if {![regexp {^ {0,3}#} [string range $markdown $stop $stop+3]] && ![string match *\n\n $result]} {
                append result "\n"
            }
        }
        set offset $stop
    }
    if {[dict size $submitted]} {fail 400 "Unexpected section field"}
    append result [string range $markdown $offset end]
    if {[lmap h [source_sections $result] {dict get $h label}] ne [lmap h [source_sections $markdown] {dict get $h label}]} {
        fail 400 "Section edits must preserve the page headings. Use the full-page editor to change the outline."
    }
    return $result
}
