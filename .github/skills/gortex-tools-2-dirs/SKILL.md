---
name: gortex-tools-2-dirs
description: "Work in the Tools +2 dirs area — 274 symbols across 34 files (96% cohesion)"
---

# Tools +2 dirs

274 symbols | 34 files | 96% cohesion

## When to Use

Use this skill when working on files in:
- ``
- `.codex/hooks/guard_no_remote_sync.py`
- `Tools/chat-thin-client-guard.py`
- `Tools/chat_screen_sources.py`
- `Tools/control-color-guard.py`
- `Tools/design-system-guard.py`
- `Tools/scopes_digest.py`
- `Tools/scopes_split.py`
- `Tools/screen-heading-guard.py`
- `Tools/test_chat_252_integration.py`
- `Tools/test_chat_interrupt_order.py`
- `Tools/test_chat_live_turn_growth.py`
- `Tools/test_chat_message_v1_render_bridge.py`
- `Tools/test_chat_native_scrolling.py`
- `Tools/test_chat_tab_bar.py`
- `Tools/test_chat_thin_client_guard.py`
- `Tools/test_chat_v1_history_loading.py`
- `Tools/test_chat_v1_live_store.py`
- `Tools/test_chatv1_attachments.py`
- `Tools/test_chatv1_blocks_tail.py`
- `Tools/test_chatv1_checklist.py`
- `Tools/test_chatv1_composer_gap.py`
- `Tools/test_chatv1_feed_projection.py`
- `Tools/test_chatv1_feed_window.py`
- `Tools/test_chatv1_local_db.py`
- `Tools/test_control_color_guard.py`
- `Tools/test_entity_sync.py`
- `Tools/test_local_db_sync.py`
- `Tools/test_markdown_markup_key.py`
- `Tools/test_pairing_link.py`
- `Tools/test_swipe_navigation.py`
- `Tools/test_table_fingerprint.py`
- `Tools/test_task_card_events.py`
- `Tools/test_xcodebuild_parallelism.py`

## Key Files

| File | Symbols |
|------|---------|
| `` | replace, sort, intersection, rstrip, rfind, ... |
| `.codex/hooks/guard_no_remote_sync.py` | deny, main, message |
| `Tools/chat-thin-client-guard.py` | scan_text, text, _call_arguments, open_index, text, ... |
| `Tools/chat_screen_sources.py` | read_chat_screen, root |
| `Tools/control-color-guard.py` | label_source, source, closures, i, expression, ... |
| `Tools/design-system-guard.py` | scan_file, icon_names_in, walk_sources, path, path, ... |
| `Tools/scopes_digest.py` | age_days, line, cell, looks_like_files, one_line, ... |
| `Tools/scopes_split.py` | row_month, main, read_rows, ym, month_title, ... |
| `Tools/screen-heading-guard.py` | overrides, text, selector, scopes, root, ... |
| `Tools/test_chat_252_integration.py` | name, read |
| `Tools/test_chat_interrupt_order.py` | condition, check, name |
| `Tools/test_chat_live_turn_growth.py` | condition, name, check |
| `Tools/test_chat_message_v1_render_bridge.py` | run, command, dev_frameworks, main, filters, ... |
| `Tools/test_chat_native_scrolling.py` | setUpClass |
| `Tools/test_chat_tab_bar.py` | texts, path, check, main, ref, ... |
| `Tools/test_chat_thin_client_guard.py` | name, check, path, found, condition, ... |
| `Tools/test_chat_v1_history_loading.py` | command, main, run, what, dev_frameworks |
| `Tools/test_chat_v1_live_store.py` | command, dev_frameworks, main, run, what |
| `Tools/test_chatv1_attachments.py` | what, command, main, dev_frameworks, run |
| `Tools/test_chatv1_blocks_tail.py` | main |
| `Tools/test_chatv1_checklist.py` | what, run, command, dev_frameworks, main |
| `Tools/test_chatv1_composer_gap.py` | test_quick_replies_belong_to_row, signature, test_executable_rules, test_reply_wiring, test_real_database_transition, ... |
| `Tools/test_chatv1_feed_projection.py` | command, tmp, core_missing_protocol_source, projection_source, main, ... |
| `Tools/test_chatv1_feed_window.py` | build_grdb, main, cwd, run, grdb_checkout, ... |
| `Tools/test_chatv1_local_db.py` | message, condition, read, body_of, source, ... |
| `Tools/test_control_color_guard.py` | test_system_dialog_is_exempt_but_external_control_is_not, test_new_file_neutral_parent_not_rejected_by_fragment_false_positive, test_disabled_rule_does_not_fail_new_file_gate, test_disabled_rules_are_found_but_do_not_fail_the_gate, test_diff_deletion_of_tint_is_not_a_gate_error_while_rule_is_disabled, ... |
| `Tools/test_entity_sync.py` | message, check, condition |
| `Tools/test_local_db_sync.py` | check, rel, condition, message, read |
| `Tools/test_markdown_markup_key.py` | run, static_checks, main, command, expect, ... |
| `Tools/test_pairing_link.py` | main |
| `Tools/test_swipe_navigation.py` | main |
| `Tools/test_table_fingerprint.py` | what, expect, run, message, dev_frameworks, ... |
| `Tools/test_task_card_events.py` | api_task_chat |
| `Tools/test_xcodebuild_parallelism.py` | setUp |

## Entry Points

- `Tools/design-system-guard.py::main`

## Connected Communities

- **Tools +1 dirs · index** (4 cross-edges)
- **Tools +1 dirs · endswith** (3 cross-edges)
- **Tools · rules · test_control_color_guard** (2 cross-edges)
- **Tools · tree** (1 cross-edges)
- **Tools · static_checks · test_chatv1_feed_projection** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-702")
explore(operation:"context", task:"understand Tools +2 dirs", format:"gcx")
relations(operation:"usages", target:{symbol:"Tools/design-system-guard.py::main"}, format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
