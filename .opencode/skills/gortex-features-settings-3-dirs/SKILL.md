---
name: gortex-features-settings-3-dirs
description: "Work in the Features/Settings +3 dirs area — 174 symbols across 8 files (90% cohesion)"
---

# Features/Settings +3 dirs

174 symbols | 8 files | 90% cohesion

## When to Use

Use this skill when working on files in:
- `Sources/Core/Models/RuntimeModels.swift`
- `Sources/Core/Networking/APIClient+Runtime.swift`
- `Sources/Features/Settings/ModelMenu.swift`
- `Sources/Features/Settings/RoleChainSheet.swift`
- `Sources/Features/Settings/RoleModelsSection.swift`
- `Sources/Features/Settings/RuntimeProvidersScreen.swift`
- `Sources/Features/Settings/RuntimeStatusScreen.swift`
- `Tools/test_runtime_catalog_sync.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/Core/Models/RuntimeModels.swift` | runtimeID, name, isSelectable, uid, raw, ... |
| `Sources/Core/Networking/APIClient+Runtime.swift` | runtimeProviders, RuntimeModelsEnvelope, runtimeProfiles, profiles, RuntimeProvidersEnvelope, ... |
| `Sources/Features/Settings/ModelMenu.swift` | options, seen, ModelMenu, disabled, problem, ... |
| `Sources/Features/Settings/RoleChainSheet.swift` | dismiss, profile, autoSwitchSection, RoleChainSheet, primary, ... |
| `Sources/Features/Settings/RoleModelsSection.swift` | RoleModelsSection, viewModel, state, roleRow, primaryProblem, ... |
| `Sources/Features/Settings/RuntimeProvidersScreen.swift` | RuntimeProvidersViewModel, api, providersTask, freshProviders, isLoading, ... |
| `Sources/Features/Settings/RuntimeStatusScreen.swift` | errorMessage, lastCheckedAt, models, isLoading, load, ... |
| `Tools/test_runtime_catalog_sync.swift` | a, main, model, p1, custom, ... |

## Entry Points

- `Tools/test_runtime_catalog_sync.swift::RuntimeCatalogSyncHostTests.main`

## Connected Communities

- **Core/Networking +11 dirs** (3 cross-edges)
- **Features/Settings · RoleModelsViewModel** (1 cross-edges)
- **Features/Settings · AIPromptsStore** (1 cross-edges)
- **Core/Networking · cached** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-151")
explore(operation:"context", task:"understand Features/Settings +3 dirs", format:"gcx")
relations(operation:"usages", target:{symbol:"Tools/test_runtime_catalog_sync.swift::RuntimeCatalogSyncHostTests.main"}, format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
