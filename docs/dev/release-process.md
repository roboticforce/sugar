# Release Process

Guide for creating releases of Sugar.

## Gitflow Branching Model

Sugar uses Gitflow for release management:

| Branch | Purpose | Version Format |
|--------|---------|----------------|
| `main` | Production releases only | `X.Y.Z` (final) |
| `develop` | Integration branch | `X.Y.Z.dev0` (development) |
| `feature/*` | New features | — |
| `release/*` | Release preparation (optional) | `X.Y.Z.rcN` |
| `hotfix/*` | Urgent production fixes | — |

### Development Workflow

1. All work happens on `develop` or feature branches
2. Version on `develop` is always `X.Y.Z.dev0` (or `.dev1`, `.dev2`, etc.)
3. Releases are created by merging `develop` → `main`
4. After release, bump `develop` to next `.dev0` version

## Version Numbering

Sugar follows [Semantic Versioning](https://semver.org/) with [PEP 440](https://peps.python.org/pep-0440/) suffixes:

- **MAJOR** (X.0.0): Breaking changes
- **MINOR** (0.X.0): New features, backward compatible
- **PATCH** (0.0.X): Bug fixes, backward compatible

### Version Progression

```
X.Y.Z.dev0 → X.Y.Z.a1 → X.Y.Z.b1 → X.Y.Z.rc1 → X.Y.Z (final)
```

On `develop`: Always use `.dev0` suffix (e.g., `3.2.1.dev0`)
On `main`: Always use final version (e.g., `3.2.0`)

## Quick Reference

### Patch Release (e.g., v2.1.0 → v2.1.1)

```bash
# 1. Update versions
# - pyproject.toml: version = "2.1.1"
# - .claude-plugin/plugin.json: "version": "2.1.1"

# 2. Update CHANGELOG.md with release notes

# 3. Commit version bump
git add pyproject.toml .claude-plugin/plugin.json CHANGELOG.md
git commit -m "chore: Release v2.1.1"

# 4. Create and push tag
git tag v2.1.1
git push && git push --tags

# 5. Create GitHub release
gh release create v2.1.1 --title "v2.1.1" --notes-file - <<EOF
## Bug Fixes
- Fix 1 description
- Fix 2 description
EOF
```

### Minor Release (e.g., v2.1.0 → v2.2.0)

Same process as patch, but include new features in changelog.

### Major Release (e.g., v2.1.0 → v3.0.0)

Same process, but:
- Document breaking changes prominently
- Include migration guide if needed
- Consider release candidate (v3.0.0-rc.1) first

## Detailed Steps

### 1. Pre-Release Checklist

- [ ] All PRs merged to `develop`
- [ ] All tests pass on `develop`: `pytest tests/`
- [ ] Code formatted: `black sugar/ tests/`
- [ ] `develop` branch is up to date: `git checkout develop && git pull`

### 2. Update Version Numbers

**pyproject.toml:**
```toml
[project]
version = "X.Y.Z"
```

**.claude-plugin/plugin.json:**
```json
{
  "version": "X.Y.Z"
}
```

**.claude-plugin/marketplace.json** (if version listed):
```json
{
  "plugins": [{
    "version": "X.Y.Z"
  }]
}
```

### 3. Update CHANGELOG.md

Add entry at the top following the existing format:

```markdown
## [X.Y.Z] - YYYY-MM-DD

### Added
- New feature descriptions

### Changed
- Change descriptions

### Fixed
- Bug fix descriptions

### Removed
- Removed feature descriptions
```

### 4. Commit the Release

```bash
git add pyproject.toml .claude-plugin/plugin.json .claude-plugin/marketplace.json CHANGELOG.md
git commit -m "chore: Release vX.Y.Z"
```

### 5. Create Git Tag

```bash
git tag vX.Y.Z
```

### 6. Merge to Main and Push

```bash
# Create PR from develop to main, or merge directly:
git checkout main
git pull origin main
git merge develop
git push origin main

# Push the tag
git push origin vX.Y.Z
# Or push all tags: git push --tags
```

### 7. Bump Develop Version

After release, bump `develop` to the next development version:

```bash
git checkout develop
# Update pyproject.toml version to X.Y.(Z+1).dev0
git add pyproject.toml
git commit -m "chore: Bump version to X.Y.(Z+1).dev0 for development"
git push origin develop
```

### 8. Create GitHub Release

```bash
gh release create vX.Y.Z \
  --title "vX.Y.Z" \
  --notes "Release notes here"
```

Or use `--notes-file` for longer notes:

```bash
gh release create vX.Y.Z \
  --title "vX.Y.Z - Release Title" \
  --notes-file release-notes.md
```

### 9. Verify Release

- [ ] Check GitHub releases page
- [ ] Verify tag appears in repository
- [ ] Test installation: `pip install sugarai==X.Y.Z` (after PyPI publish)

## Package Publishing

### PyPI (Python package)

If publishing to PyPI:

```bash
# Build package
python -m build

# Upload to PyPI
python -m twine upload dist/*
```

### npm (MCP server)

When releasing changes to the MCP server (`packages/mcp-server`):

```bash
cd packages/mcp-server

# Update version in package.json
# Then publish (requires npm login with 2FA)
npm login
npm publish
```

**Version sync:** Keep `packages/mcp-server/package.json` version aligned with major Sugar releases when MCP functionality changes.

## macOS DMG signing and notarization (optional)

The release workflow builds the universal `SugarDash.app`/DMG on `macos-latest`.
By default it is **ad-hoc signed** exactly as before: the DMG is attached to the
GitHub Release and recipients may need one right-click **Open** (or
`xattr -dr com.apple.quarantine`) the first time. The release itself is not
blocked by macOS packaging: the DMG job has `continue-on-error: true`.

For a warning-free download, configure these **optional repository/environment
secrets** (never commit credentials):

| Secret | Required for | Meaning |
|---|---|---|
| `SUGAR_CODESIGN_IDENTITY` | signing | Exact `Developer ID Application: Name (TEAMID)` identity |
| `SUGAR_CODESIGN_CERTIFICATE` | signing | Base64 of the exported Developer ID Application `.p12` |
| `SUGAR_CODESIGN_CERTIFICATE_PASSWORD` | signing | Password for that `.p12` |
| `SUGAR_NOTARY_PROFILE` | notarization | Keychain profile name used by `notarytool` (for example `sugar-notary`) |
| `SUGAR_NOTARY_APPLE_ID` | notarization | Apple ID for the notary credential |
| `SUGAR_NOTARY_TEAM_ID` | notarization | Apple Developer Team ID |
| `SUGAR_NOTARY_PASSWORD` | notarization | App-specific password for the Apple ID |

Setup outline:

1. Export the **Developer ID Application** certificate from Keychain Access as
   a `.p12`; base64-encode it and set `SUGAR_CODESIGN_CERTIFICATE` plus its
   password as secrets.
2. Create an app-specific password for the Apple ID (or use a supported
   notarytool API key) and set the notary secrets above.
3. Keep the secrets at repository level or in a protected `release` environment;
   the workflow only references them, and the macOS job logs are masked.
4. No secrets are required for a normal release; the ad-hoc DMG path is unchanged.

With signing configured, the job imports the certificate into a temporary
keychain, builds with `build-dmg.sh --universal --identity ...`, signs the app and
DMG with hardened runtime/timestamps, and — when notary credentials are present —
stores a temporary `notarytool` profile, submits with `--wait`, and staples the
ticket. The temporary keychain and `.p12` are deleted in an `always()` step.

If `SUGAR_CODESIGN_IDENTITY` is set but the certificate secret is missing, the
macOS job fails clearly (the release still succeeds because packaging is
`continue-on-error`). If notary credentials are incomplete, it builds a signed
but **un-notarized** DMG and emits a warning; it never claims notarization
succeeded. Verifying a notarized build requires the real Apple credentials:

```bash
hdiutil verify apps/macos/dist/SugarDash-*.dmg
codesign --verify --deep --strict --verbose=2 /Applications/SugarDash.app
spctl --assess --type execute --verbose /Applications/SugarDash.app
xcrun stapler validate apps/macos/dist/SugarDash-*.dmg
```

Without credentials, verification is limited to the ad-hoc build and DMG
integrity; notarization cannot be performed or verified in this repository.

## Rollback

If a release needs to be rolled back:

```bash
# Delete the tag locally and remotely
git tag -d vX.Y.Z
git push origin --delete vX.Y.Z

# Delete the GitHub release via web UI or:
gh release delete vX.Y.Z --yes
```

## Release Notes Template

```markdown
## What's New

Brief summary of the release.

### New Features
- Feature 1
- Feature 2

### Bug Fixes
- Fix 1 (#issue-number)
- Fix 2 (#issue-number)

### Breaking Changes
- Change 1 (if any)

### Upgrade Notes
- Any special upgrade instructions
```
