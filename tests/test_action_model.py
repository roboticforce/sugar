"""The Action's default model must be one Anthropic still serves.

Claude Sonnet 4.5 was retired on 30 Nov 2026 (Anthropic model deprecations), and
the Action's default still pointed at ``claude-sonnet-4-5`` — so every workflow
that did not set ``model`` got a 404 ``not_found_error``. The second action
manifest, ``action/action.yml``, was worse: ``claude-sonnet-4-20250514``, retired
in June 2026.

Two guards live here:

1. The default is a model Anthropic currently serves, and both manifests plus the
   entrypoint constant agree, so the next retirement is one edit, not three.
2. No shipped surface (action manifests, workflows, action docs, Marketplace
   listing) mentions a retired or imminently retired model id.

Update ``ACTIVE_MODELS`` / ``RETIRED_MODELS`` from
https://platform.claude.com/docs/en/about-claude/model-deprecations when they change —
and add the retirement date next to the id, because the point of this file is that
somebody looked at the page.
"""

from __future__ import annotations

import ast
import re
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[1]

# Anthropic-served at 2026-12-10.
ACTIVE_MODELS = {
    "claude-sonnet-5-5",
    "claude-sonnet-5",
    "claude-sonnet-4-6",
    "claude-opus-5-5",
    "claude-opus-5",
    "claude-opus-4-8",
    "claude-opus-4-7",
    "claude-opus-4-6",
    "claude-haiku-5-5",
    "claude-haiku-4-5-20251001",
    "claude-fable-5-2",
    "claude-mythos-5-2",
}

RETIRED_MODELS = {
    "claude-sonnet-4-5",  # retired 2026-11-30 (includes the undated alias)
    "claude-sonnet-4-5-20250929",
    "claude-sonnet-4-20250514",
    "claude-sonnet-4",  # undated alias of the 2025-05-14 model
    "claude-opus-4-20250514",
    "claude-opus-4-1-20250805",
    "claude-3-7-sonnet-20250219",
    "claude-3-5-haiku-20241022",
    "claude-3-haiku-20240307",
}

# Still served, but retired on 2027-01-22: do not start anybody on it.
SOON_RETIRED_MODELS = {"claude-opus-4-5-20251101", "claude-opus-4-5"}

SHIPPED_SURFACES = [
    "action.yml",
    "action/entrypoint.py",
    "action/README.md",
    "action/SETUP_SUMMARY.md",
    "MARKETPLACE.md",
    ".github/workflows/issue-responder.yml",
]


def _manifest_defaults() -> dict[str, str]:
    """The single action manifest. A second one (action/action.yml) used to exist,
    defaulted to a model retired in June 2026, and could never build: its Dockerfile
    needs the repo root as context. It was deleted rather than kept in step."""
    data = yaml.safe_load((ROOT / "action.yml").read_text())
    return {"action.yml": data["inputs"]["model"]["default"]}


def _entrypoint_default() -> str:
    tree = ast.parse((ROOT / "action/entrypoint.py").read_text())
    for node in tree.body:
        if isinstance(node, ast.Assign) and any(
            getattr(target, "id", None) == "DEFAULT_MODEL" for target in node.targets
        ):
            return ast.literal_eval(node.value)
    raise AssertionError("action/entrypoint.py no longer defines DEFAULT_MODEL")


def test_every_manifest_and_the_entrypoint_agree_on_one_default():
    defaults = _manifest_defaults()
    assert len(set(defaults.values())) == 1, f"defaults disagree: {defaults}"
    default = defaults["action.yml"]
    assert (
        _entrypoint_default() == default
    ), "entrypoint fallback drifted from action.yml"


def test_the_default_model_is_one_anthropic_serves():
    default = _manifest_defaults()["action.yml"]
    assert default not in RETIRED_MODELS, f"{default} is retired; default would 404"
    assert default not in SOON_RETIRED_MODELS, f"{default} retires 2027-01-22"
    assert (
        default in ACTIVE_MODELS
    ), f"{default} is not in the active list (add it if verified)"


@pytest.mark.parametrize("surface", SHIPPED_SURFACES)
def test_no_shipped_surface_names_a_retired_model(surface):
    text = (ROOT / surface).read_text()
    offenders = [
        model
        for model in RETIRED_MODELS | SOON_RETIRED_MODELS
        if re.search(rf"(?<![\w.-]){re.escape(model)}(?![\w.-])", text)
    ]
    assert not offenders, f"{surface} still names retired model(s): {sorted(offenders)}"


def test_the_examples_are_runnable_as_written():
    """Examples are copied by customers; a retired id in one is a support ticket."""
    for example in (ROOT / "action/examples").glob("*.yml"):
        data = yaml.safe_load(example.read_text())
        for job in (data.get("jobs") or {}).values():
            for step in job.get("steps", []):
                model = (step.get("with") or {}).get("model")
                if model:
                    assert model in ACTIVE_MODELS, f"{example.name} uses {model}"
