# Copyright Jerily LTD. All Rights Reserved.
# SPDX-FileCopyrightText: 2026 Neofytos Dimitriou (neo@jerily.cy)
# SPDX-License-Identifier: BSD-3-Clause

# Register the package and load its dependencies.
if {![package vsatisfies [package provide Tcl] 8.6-10]} {return}
package ifneeded ttrek-web-wiki 5.1.3 [list source [file join $dir library ttrek-web-wiki.tcl]]

# Locate the manifest without loading application services.
package ifneeded ttrek-web-wiki::manifest 5.1.3 [list apply {{dir} {
    package require ttrek-web-core 0.3.3
    ::ttrek::web::core::register ttrek-web-wiki $dir
    package provide ttrek-web-wiki::manifest 5.1.3
}} $dir]

package ifneeded ttrek-web-wiki::handler 1.2 [list source [file join $dir library handler.tcl]]
