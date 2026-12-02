# MCP Registry publishing (GitHub Copilot app + MCP clients)

Sugar publishes two MCP servers to the official
[MCP Registry](https://registry.modelcontextprotocol.io): **Sugar Tasks** and
**Sugar Memory**. The GitHub Copilot app (and other MCP clients that browse the
registry) can discover and install them by name.

This page covers the manifests, PyPI ownership verification, validation,
manual/OIDC publishing, the Copilot-app install path, and the verified
`3.11.4` publication status. Publishing remains a **manual release action**;
see [Publication status](#41-publication-status) below.

## Registry names and manifests

| Server | Registry name | Manifest | PyPI | Invocation |
|---|---|---|---|---|
| Sugar Tasks | `io.github.roboticforce/sugar-tasks` | `.mcp/server-tasks.json` | `sugarai` | `sugar mcp tasks` |
| Sugar Memory | `io.github.roboticforce/sugar-memory` | `.mcp/server-memory.json` | `sugarai` | `sugar mcp memory` |

Both manifests use the official schema
`https://static.modelcontextprotocol.io/schemas/2025-12-11/server.schema.json`,
version `3.11.4` (published; update both manifests on each release), PyPI
`registryType: "pypi"`, identifier `sugarai`, stdio transport, and package
arguments `[mcp, tasks]` / `[mcp, memory]`.

The same PyPI distribution (`sugarai`) provides both console commands; the
registry stores two independent metadata records.

## 1. Release the PyPI package first

The registry only stores metadata. Before publishing, the package version in
each manifest must already exist on PyPI, and its **README description** must
contain the matching ownership token.

1. On a release PR, align the package and registry metadata for the release:
   - `pyproject.toml`: `X.Y.Z.devN` → `X.Y.Z`
   - `.mcp/server-tasks.json.version` and `.mcp/server-memory.json.version`: `X.Y.Z`
2. The README contains hidden PyPI ownership tokens on their own lines:

   ```markdown
   <!-- mcp-name: io.github.roboticforce/sugar-tasks -->
   <!-- mcp-name: io.github.roboticforce/sugar-memory -->
   ```

   PyPI renders the README as the package description. The token must match the
   `name` in the corresponding manifest exactly and be followed by a boundary
   (newline, whitespace, HTML tag, or `-->`). Do not append trailing punctuation
   such as a period directly to the name.
3. Create the release tag/version through the normal release process and let the
   `release.yml` workflow publish `sugarai==3.11.4` to PyPI. The registry
   publisher will reject a version that is not on PyPI (or whose README lacks
   the token for that server name).
4. Confirm the published package description contains the tokens:

   ```bash
   curl -fsS https://pypi.org/pypi/sugarai/3.11.4/json \
     | python -c 'import json,sys; d=json.load(sys.stdin); print(d["info"]["description"][:2000])'
   ```

The MCP Registry is a **metadata registry**, not a package host. Sugar is not
published to PyPI by the registry workflow.

## 2. Install and validate `mcp-publisher`

Use the official CLI from
[modelcontextprotocol/registry](https://github.com/modelcontextprotocol/registry).
Pin the release and verify the Sigstore bundle in CI (the workflow does this);
for a local one-off:

```bash
VERSION=v1.8.21
os="$(uname -s | tr '[:upper:]' '[:lower:]')"
arch="$(uname -m | sed 's/x86_64/amd64/;s/aarch64/arm64/')"
curl -fL -o mcp-publisher.tar.gz \
  "https://github.com/modelcontextprotocol/registry/releases/download/${VERSION}/mcp-publisher_${os}_${arch}.tar.gz"
tar xzf mcp-publisher.tar.gz mcp-publisher
sudo mv mcp-publisher /usr/local/bin/   # or keep it in this directory
```

Validate both manifests without publishing:

```bash
mcp-publisher validate .mcp/server-tasks.json
mcp-publisher validate .mcp/server-memory.json
# or the helper:
scripts/publish_mcp_registry.sh all validate
```

A valid manifest prints `✅ server.json is valid`. Validation also checks the
current official schema and registry constraints; it does not publish.

## 3. Authenticate and publish

### Interactive GitHub login (local/manual)

The namespace `io.github.roboticforce` must be controlled by the authenticated
GitHub account (org owner/member with the required role). For org publishing,
use GitHub OIDC in Actions or a PAT with `read:org` (classic) /
Members read-only (fine-grained); no repository scopes are needed.

```bash
mcp-publisher login github
```

Then publish each server. `mcp-publisher publish` reads `server.json` from the
current directory, so copy the manifest first:

```bash
for manifest in .mcp/server-tasks.json .mcp/server-memory.json; do
  cp "$manifest" server.json
  mcp-publisher publish
done
rm -f server.json
```

Or use the helper after authenticating:

```bash
scripts/publish_mcp_registry.sh all publish
```

### GitHub Actions OIDC (recommended for releases)

The manual workflow `.github/workflows/publish-mcp.yml`:

- only runs via **Actions → Publish MCP Registry servers → Run workflow**;
- accepts `servers=all|tasks|memory` and `dry_run` (default **true**);
- verifies and installs the pinned official `mcp-publisher`;
- validates every selected manifest first;
- authenticates with `mcp-publisher login github-oidc` using `id-token: write`;
- publishes only when `dry_run=false`.

It does not run on pushes/tags, does not publish PyPI, and stores no
credentials (no credentials are committed to this repository). Ensure the PyPI version and README tokens are already released
before running it. For a dry run, leave `dry_run` checked.

## 4. Verify publication

Use the registry API (v0.1 current at time of writing):

```bash
curl -fsS "https://registry.modelcontextprotocol.io/v0.1/servers?search=io.github.roboticforce/sugar-tasks"
curl -fsS "https://registry.modelcontextprotocol.io/v0.1/servers?search=io.github.roboticforce/sugar-memory"
```

The result should include the server metadata and package/version. You can also
browse the web registry at <https://registry.modelcontextprotocol.io/>. If
validation/publish reports an ownership error, confirm the PyPI release contains
the exact `mcp-name:` token and that the manifest name/version match the
released package.

## 4.1 Publication status

**Published and verified: 2026-12-01.** Both registry records are active at
version `3.11.4`:

| Server | Version | Registry status | Published (UTC) | Registry API |
|---|---|---|---|---|
| `io.github.roboticforce/sugar-tasks` | `3.11.4` | `active`, `isLatest: true` | `2026-12-01T19:49:11Z` | <https://registry.modelcontextprotocol.io/v0.1/servers?search=io.github.roboticforce/sugar-tasks> |
| `io.github.roboticforce/sugar-memory` | `3.11.4` | `active`, `isLatest: true` | `2026-12-01T19:49:12Z` | <https://registry.modelcontextprotocol.io/v0.1/servers?search=io.github.roboticforce/sugar-memory> |

What was verified:

1. `sugarai==3.11.4` is on PyPI (<https://pypi.org/project/sugarai/3.11.4/>)
   with a wheel and sdist; the PyPI package description contains both hidden
   ownership tokens:
   `<!-- mcp-name: io.github.roboticforce/sugar-tasks -->` and
   `<!-- mcp-name: io.github.roboticforce/sugar-memory -->`.
2. Both manifests validated with official `mcp-publisher` v1.8.21.
3. The manual GitHub Actions OIDC workflow completed successfully:
   <https://github.com/roboticforce/sugar/actions/runs/46730605569>
   (`servers=all`, `dry_run=false`), logging:
   `✓ Server io.github.roboticforce/sugar-tasks version 3.11.4` and
   `✓ Server io.github.roboticforce/sugar-memory version 3.11.4`.
4. The v0.1 registry API returns one active `isLatest` record per search, with
   the expected `sugarai==3.11.4` PyPI package, stdio transport and package
   arguments.

**GitHub MCP Registry / Copilot app visibility:** the official MCP Registry
publication above is complete. GitHub's curated `github.com/mcp` surface is a
separate listing/discovery surface; a search of `github.com/mcp` on
2026-12-01 did **not** show Sugar. Availability in the Copilot app's curated
surface is not claimed here. GitHub's curated MCP Registry is manually
curated/indexed rather than an automatic mirror of every official-registry
server; if Sugar is not synced automatically, a separate GitHub
nomination/curation step is required. Check `github.com/mcp` and the Copilot
app before claiming a listing, and follow GitHub's current MCP
Registry/partner process for any nomination. The official registry records are
the authoritative publication evidence.

**Copilot app plugin marketplace:** Sugar also publishes a public GitHub
Copilot plugin marketplace at
<https://github.com/roboticforce/copilot-plugins>. In the Copilot app, add that
repository URL as a marketplace in **Customize → Plugins/MCP → Add marketplace**
and install the **Sugar** plugin; it provisions local `sugar mcp tasks` /
`sugar mcp memory` servers. See the
[plugin install guide](https://github.com/roboticforce/copilot-plugins/blob/main/docs/install-copilot-app.md).
The marketplace is the current Copilot-app install path while the curated
`github.com/mcp` listing remains a separate discovery surface.

## 5. Update / re-publish

For every new Sugar release that should appear in the registry:

1. Bump the package version normally; set both manifests' `version` (and the
   package `version`) to the new release version.
2. Publish the PyPI package first; confirm its README contains both tokens.
3. Validate both manifests.
4. Run the manual publish workflow (or `scripts/publish_mcp_registry.sh all
   publish`) for the new version.

Re-publishing the **same** version with different metadata may be rejected;
publish a new package version instead. The registry retains version history.
If a server should be deprecated/removed, use the registry's status tooling
(`mcp-publisher status --help`) and update this page; do not silently delete
metadata.

## 6. Install in the GitHub Copilot app

Once published and verified:

1. Open the GitHub Copilot app's MCP/Extensions browser (it reads the official
   MCP Registry), or add the public Sugar plugin marketplace
   <https://github.com/roboticforce/copilot-plugins> under **Customize →
   Plugins/MCP → Add marketplace**.
2. Search for **Sugar Tasks** or **Sugar Memory** (or the full registry names).
3. Install the server. The registry metadata tells Copilot the PyPI package,
   stdio transport, and package arguments; Copilot resolves `sugarai` and runs
   the equivalent of `sugar mcp tasks` / `sugar mcp memory`.
4. Choose the project/working directory. Sugar looks for `.sugar/` in the
   current directory or its parents; the task board and project memory live
   there.
5. Start a Copilot chat/task and ask the agent to use the Sugar tasks/memory
   tools. No API key or account is required for local use; for a shared board,
   configure `SUGAR_BOARD_URL` / `SUGAR_BOARD_TOKEN` in the server environment.

For local CLI/agent installs, the equivalent commands are:

```bash
claude mcp add sugar-tasks -- sugar mcp tasks
claude mcp add sugar       -- sugar mcp memory
```

See [installation](user/installation-guide.md) and the
[local dashboard](local-dashboard.md) for project setup. GitHub Copilot is a
third-party product; Sugar is not affiliated with or endorsed by GitHub.

## Security and limitations

- No repository secrets are stored in this repo or in manifests. Publishing
  uses GitHub OIDC (or an operator-provided login) and is never automatic.
- Manifests contain only public metadata; no prompts, credentials, tokens or
  customer data.
- The MCP Registry is in preview; schema/API behavior may change. Validate with
  the current `mcp-publisher` before relying on a publish.
- PyPI ownership is proven by the README token, not a separate registry secret;
  anyone who can alter the released package description can satisfy it. Protect
  the PyPI account and release workflow.
- This page records the verified official-registry publication. It does not
  make future publishes automatic, and it does not claim a GitHub-curated
  `github.com/mcp` or Copilot-app listing until that is independently visible.
