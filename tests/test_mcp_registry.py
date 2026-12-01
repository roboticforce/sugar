"""Validate MCP Registry manifests, ownership tokens and publishing assets.

These are local structural checks. The official `mcp-publisher validate` command
also validates against the live registry schema before publishing; CI must not
need network access or real registry/PyPI credentials.
"""

from __future__ import annotations

import json
import os
import re
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MANIFEST_DIR = ROOT / ".mcp"
TASKS = MANIFEST_DIR / "server-tasks.json"
MEMORY = MANIFEST_DIR / "server-memory.json"
SCHEMA_URL = (
    "https://static.modelcontextprotocol.io/schemas/2025-12-11/server.schema.json"
)
TASKS_NAME = "io.github.roboticforce/sugar-tasks"
MEMORY_NAME = "io.github.roboticforce/sugar-memory"
NAME_RE = re.compile(r"^[a-zA-Z0-9.-]+/[a-zA-Z0-9._-]+$")
SEMVER_RE = re.compile(r"^\d+\.\d+\.\d+$")


def _load(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def _release_base_version() -> str:
    project = tomllib.loads((ROOT / "pyproject.toml").read_text(encoding="utf-8"))
    version = str(project["project"]["version"])
    # develop uses e.g. 3.11.5.dev0; the release/manifests use 3.11.4 until the
    # next release PR bumps them.
    return version.split(".dev", 1)[0]


def _version_tuple(value: str) -> tuple[int, ...]:
    assert SEMVER_RE.fullmatch(value), value
    return tuple(int(part) for part in value.split("."))


def _validate_manifest(
    manifest: dict, expected_name: str, expected_args: list[str]
) -> None:
    assert manifest["$schema"] == SCHEMA_URL
    assert manifest["name"] == expected_name
    assert NAME_RE.fullmatch(manifest["name"])
    assert isinstance(manifest["title"], str) and 0 < len(manifest["title"]) <= 100
    assert isinstance(manifest["description"], str)
    assert 0 < len(manifest["description"]) <= 100, len(manifest["description"])
    assert manifest["repository"] == {
        "url": "https://github.com/roboticforce/sugar",
        "source": "github",
    }
    release = _release_base_version()
    assert SEMVER_RE.fullmatch(manifest["version"])
    # Manifests may still point at the last released version on develop between
    # releases, but must never advertise a version ahead of the release base.
    assert _version_tuple(manifest["version"]) <= _version_tuple(release)
    assert manifest.get("websiteUrl", "").startswith("https://")

    packages = manifest["packages"]
    assert isinstance(packages, list) and len(packages) == 1
    package = packages[0]
    assert package["registryType"] == "pypi"
    assert package["identifier"] == "sugarai"
    assert package["version"] == manifest["version"]
    assert package["transport"] == {"type": "stdio"}
    arguments = package["packageArguments"]
    assert isinstance(arguments, list)
    assert [argument["type"] for argument in arguments] == ["positional", "positional"]
    assert [argument["value"] for argument in arguments] == expected_args
    # No secrets in public metadata.
    encoded = json.dumps(manifest).lower()
    for marker in ("token", "secret", "password", "api_key", "apikey"):
        assert marker not in encoded


class TestManifests:
    def test_tasks_manifest(self):
        manifest = _load(TASKS)
        _validate_manifest(manifest, TASKS_NAME, ["mcp", "tasks"])

    def test_memory_manifest(self):
        manifest = _load(MEMORY)
        _validate_manifest(manifest, MEMORY_NAME, ["mcp", "memory"])

    def test_manifests_are_distinct_server_names(self):
        assert _load(TASKS)["name"] != _load(MEMORY)["name"]
        assert _load(TASKS)["packages"][0]["identifier"] == "sugarai"
        assert _load(MEMORY)["packages"][0]["identifier"] == "sugarai"

    def test_pyproject_registry_identity_points_at_tasks(self):
        project = tomllib.loads((ROOT / "pyproject.toml").read_text(encoding="utf-8"))
        assert project["tool"]["mcp"]["mcpName"] == TASKS_NAME

    def test_no_environment_variables_are_required(self):
        for path in (TASKS, MEMORY):
            package = _load(path)["packages"][0]
            assert not package.get("environmentVariables")


class TestReadmeOwnershipTokens:
    def _readme(self) -> str:
        return (ROOT / "README.md").read_text(encoding="utf-8")

    def test_tokens_exist_for_both_servers(self):
        readme = self._readme()
        assert f"<!-- mcp-name: {TASKS_NAME} -->" in readme
        assert f"<!-- mcp-name: {MEMORY_NAME} -->" in readme

    def test_tokens_have_correct_boundaries_and_are_on_their_own_lines(self):
        readme = self._readme()
        pattern = re.compile(
            r"<!--\s*mcp-name:\s*(?P<name>[^\s]+?)(?P<after>\s+-->|-->|\s|$)",
            re.MULTILINE,
        )
        found = {match.group("name") for match in pattern.finditer(readme)}
        assert {TASKS_NAME, MEMORY_NAME} <= found
        # A sentence-ending punctuation immediately after the name would break
        # the registry's ownership check.
        for line in readme.splitlines():
            if "mcp-name:" in line:
                assert line.strip().startswith("<!--")
                assert line.strip().endswith("-->")

    def test_no_secret_markers_in_readme_tokens(self):
        readme = self._readme()
        assert "ghp_" not in readme
        assert "pypi-" not in readme


class TestPublishingAssets:
    def test_docs_cover_registry_workflow(self):
        docs = (ROOT / "docs" / "mcp-registry.md").read_text(encoding="utf-8").lower()
        for needle in (
            "pypi",
            "mcp-publisher validate",
            "mcp-publisher publish",
            "github-oidc",
            "id-token: write",
            "registry.modelcontextprotocol.io",
            "/v0.1/servers",
            "copilot",
            "ownership",
            "re-publish",
            "manual",
            "no credentials",
        ):
            assert needle.lower() in docs, needle

    def test_docs_index_links_registry_page(self):
        index = (ROOT / "docs" / "README.md").read_text(encoding="utf-8")
        assert "mcp-registry.md" in index

    def test_workflow_is_manual_and_uses_official_publisher(self):
        workflow = (ROOT / ".github" / "workflows" / "publish-mcp.yml").read_text(
            encoding="utf-8"
        )
        assert "workflow_dispatch:" in workflow
        assert "push:" not in workflow
        assert "tags:" not in workflow
        assert "mcp-publisher validate" in workflow
        assert "mcp-publisher publish" in workflow
        assert "login github-oidc" in workflow
        assert "id-token: write" in workflow
        assert "dry_run" in workflow
        assert "secrets." not in workflow
        assert "MCP_PUBLISHER_VERSION" in workflow

    def test_script_is_executable_and_has_no_credentials(self):
        script_path = ROOT / "scripts" / "publish_mcp_registry.sh"
        assert script_path.is_file()
        if os.name != "nt":
            # Windows checkouts do not expose POSIX execute bits; the shebang
            # and invocation via bash remain valid there.
            assert script_path.stat().st_mode & 0o111
        script = script_path.read_text(encoding="utf-8")
        assert "mcp-publisher" in script
        assert "validate" in script
        assert "publish" in script
        for marker in ("ghp_", "PYPI_TOKEN", "pypi-", "password="):
            assert marker not in script

    def test_manifest_versions_are_not_ahead_of_the_project(self):
        # Registry manifests track released versions and must never advertise a
        # version ahead of the current release base on develop.
        project = tomllib.loads((ROOT / "pyproject.toml").read_text(encoding="utf-8"))
        current = str(project["project"]["version"]).split(".dev", 1)[0]
        for path in (TASKS, MEMORY):
            manifest_version = _load(path)["version"]
            assert _version_tuple(manifest_version) <= _version_tuple(current)
