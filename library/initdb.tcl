# Copyright Jerily LTD. All Rights Reserved.
# SPDX-FileCopyrightText: 2026 Neofytos Dimitriou (neo@jerily.cy)
# SPDX-License-Identifier: BSD-3-Clause

# Explicit maintenance operation. Mounting and handling requests never create schema.
proc ::ttrek::web::wiki::initdb {connection} {
    variable root
    db_apply_schema $connection [file join $root sql schema.json] -additive true
}

# Provision an empty top-level folder when a host enables browser-created content.
proc ::ttrek::web::wiki::ensure_root {store} {
    set db [dict get $store -connection]
    set row [dict merge [identity $store /] [dict create parent_path / item_type folder title [dict get $store -title] \
        markdown {} source_path {} source_markdown {} revision 0 active 1 updated_at [now]]]
    set insert [db_values [db_insert web_wiki_items] $row]
    if {[::tpersist::db_dialect $db] eq "mysql"} {
        try {db_execute $db $insert} trap {TDBC CONSTRAINT_VIOLATION 23000 MYSQL 1062} {} {}
    } else {
        db_execute $db [db_on_conflict $insert {domain path} {}]
    }
}
