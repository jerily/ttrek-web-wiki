# Copyright Jerily LTD. All Rights Reserved.
# SPDX-FileCopyrightText: 2026 Neofytos Dimitriou (neo@jerily.cy)
# SPDX-License-Identifier: MIT.

# Load the wiki package and its storage dependencies.
package require -exact ttrek-web-wiki::manifest 2.2.0
package require Tcl
package require tpersist
package require cmark_gfm 0.1.2
package require tpathexp
package require jinja2
package require tjson
package require topenapi 0.2

namespace eval ::ttrek::web::wiki {
    variable root [file dirname [file dirname [info script]]]
    namespace import ::tpersist::db_*
}
source [file join $::ttrek::web::wiki::root library content.tcl]
source [file join $::ttrek::web::wiki::root library initdb.tcl]
source [file join $::ttrek::web::wiki::root library sections.tcl]
source [file join $::ttrek::web::wiki::root library templates.tcl]
source [file join $::ttrek::web::wiki::root library http.tcl]
source [file join $::ttrek::web::wiki::root library mount.tcl]
package provide ttrek-web-wiki 2.2.0
