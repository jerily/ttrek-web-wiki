# Copyright Jerily LTD. All Rights Reserved.
# SPDX-FileCopyrightText: 2026 Neofytos Dimitriou (neo@jerily.cy)
# SPDX-License-Identifier: MIT.

# Register the package and load its dependencies.
if {![package vsatisfies [package provide Tcl] 8.6-10]} {return}
package ifneeded ttrek-web-wiki 1.2.1 [list source [file join $dir library ttrek-web-wiki.tcl]]

# Locate the manifest without loading application services.
package ifneeded ttrek-web-wiki::manifest 1.2.1 [list apply {{dir} {
    package require ttrek-web-core 0.2.6
    ::ttrek::web::core::register ttrek-web-wiki $dir
    package provide ttrek-web-wiki::manifest 1.2.1
}} $dir]

package ifneeded ttrek-web-wiki::handler 1.0 [list source [file join $dir library handler.tcl]]
