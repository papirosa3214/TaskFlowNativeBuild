---
name: gortex-designsystem-components-4-dirs
description: "Work in the DesignSystem/Components +4 dirs area — 190 symbols across 15 files (85% cohesion)"
---

# DesignSystem/Components +4 dirs

190 symbols | 15 files | 85% cohesion

> Состав файлов обновлён 27.12.2026 (MAK-331): из списка убраны файлы,
> удалённые ранее (MAK-449). Полные числа символов и связей пересчитает
> `gortex init --skills` при следующей генерации скиллов.

## When to Use

Use this skill when working on files in:
- `Sources/DesignSystem/Components/AvatarDirectory.swift`
- `Sources/DesignSystem/Components/RoleAvatarAsset.swift`
- `Sources/DesignSystem/Components/RoleAvatarView.swift`
- `Sources/DesignSystem/Components/TFAvatar.swift`
- `Sources/DesignSystem/Components/TFBadge.swift`
- `Sources/DesignSystem/Components/TFGroupAvatar.swift`
- `Sources/DesignSystem/Components/TFRolePortrait.swift`
- `Sources/DesignSystem/Components/TFTaskRow.swift`
- `Sources/DesignSystem/Components/TFTeamAvatarStack.swift`
- `Sources/DesignSystem/Theme/Color+Palette.swift`
- `Sources/Features/Roles/RoleChatListRow.swift`
- `Sources/Features/Roles/TeamAppearanceSheet.swift`
- `Sources/Features/Settings/EditProfileScreen.swift`
- `Tests/ChatHomeRoleSplitTests.swift`
- `Tests/RoleAvatarAssetTests.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/DesignSystem/Components/AvatarDirectory.swift` | next, urls, load, shared, map, ... |
| `Sources/DesignSystem/Components/RoleAvatarAsset.swift` | TeamAvatarAppearance, id, name, storageKey, TeamAvatarAnimation, ... |
| `Sources/DesignSystem/Components/RoleAvatarView.swift` | url, size, role, RoleAvatarView, localPhoto, ... |
| `Sources/DesignSystem/Components/TFAvatar.swift` | tint, TFAvatar.<init>, ringNode, teamIDs, fullURL, ... |
| `Sources/DesignSystem/Components/TFBadge.swift` | TFOverduePill, body, TFOverduePill.<init> |
| `Sources/DesignSystem/Components/TFGroupAvatar.swift` | scalePercent, hash, TFGroupAvatar, identity, size, ... |
| `Sources/DesignSystem/Components/TFRolePortrait.swift` | wantsLoop, inner, avatarAnimationAllowed, budget, crop, ... |
| `Sources/DesignSystem/Components/TFTaskRow.swift` | title, isDone, descriptionLines, model, metadata, ... |
| `Sources/DesignSystem/Components/TFTeamAvatarStack.swift` | side, avatar, shown, TFTeamAvatarStack, avatarAppearance, ... |
| `Sources/DesignSystem/Theme/Color+Palette.swift` | TFHexDefault, unassigned |
| `Sources/Features/Roles/RoleChatListRow.swift` | size, body, tint, RoleMemberAvatar, initials, ... |
| `Sources/Features/Roles/TeamAppearanceSheet.swift` | selected, secretaryVariant, dismiss, showsSecretaryVariants, animated, ... |
| `Sources/Features/Settings/EditProfileScreen.swift` | user, body, avatarURLOverride, ProfileAccountRow, avatarURL |
| `Tests/ChatHomeRoleSplitTests.swift` | testKnownExternalKeysStayExternal, testResearcherStaysInternal, testClaudeCodeIsExternal, testHermesWithoutKeyIsExternal, testSecretaryStaysInternal, ... |
| `Tests/RoleAvatarAssetTests.swift` | testHumanAndUnknownAccountsKeepTheirExistingAvatarFallback, testInfraEngineerHasPortraitOnlyInIllustrationSet |

## Connected Communities

- **DesignSystem/Components +1 dirs · TaskPlanStepLine** (2 cross-edges)
- **DesignSystem/Components · imageName** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-540")
explore(operation:"context", task:"understand DesignSystem/Components +4 dirs", format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
