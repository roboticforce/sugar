"""Tests for the visual Trends view in web Mission Control.

The dashboard is one static HTML page with no JavaScript runtime in tests, so
these pin the served-HTML contract plus the live ``/api/trends`` response shape:
the Trends tab/controls, inline-SVG chart hooks, per-series legend/table, cost
caveat, empty/loading/error/read-only states, no CDN scripts, and graceful
degradation. The event-spine fixture also proves the endpoint the UI calls is
available and returns the fields the view renders.
"""

from __future__ import annotations

import pytest
from starlette.testclient import TestClient

from sugar.dashboard.app import create_app


@pytest.fixture
def client(tmp_path):
    app = create_app(str(tmp_path / "sugar.db"))
    with TestClient(app) as test_client:
        yield test_client


@pytest.fixture
def html(client):
    response = client.get("/")
    assert response.status_code == 200
    assert response.headers["content-type"].startswith("text/html")
    return response.text


@pytest.fixture
def spine_client(tmp_path):
    app = create_app(
        str(tmp_path / "sugar.db"),
        events_db=str(tmp_path / "events.db"),
    )
    with TestClient(app) as test_client:
        yield test_client


def _seed_events(client: TestClient) -> None:
    events = [
        {
            "kind": "task.created",
            "harness": "dsh",
            "actor": "alice",
            "project": "sugar",
            "ts": "2026-12-01T10:00:00Z",
        },
        {
            "kind": "task.completed",
            "harness": "dsh",
            "actor": "alice",
            "project": "sugar",
            "ts": "2026-12-01T11:00:00Z",
        },
        {
            "kind": "task.failed",
            "harness": "codex",
            "actor": "bob",
            "project": "other",
            "ts": "2026-12-01T12:00:00Z",
        },
        {
            "kind": "usage.reported",
            "harness": "dsh",
            "actor": "alice",
            "project": "sugar",
            "ts": "2026-12-01T13:00:00Z",
            "payload": {"tokens_in": 100, "tokens_out": 40, "cost_usd": 0.012},
        },
    ]
    for event in events:
        response = client.post("/api/events", json=event)
        assert response.status_code == 201, response.text


def test_trends_is_a_top_level_tab_between_traces_and_audit(html):
    assert 'id="view-switch"' in html
    assert 'data-view="trends"' in html
    assert ">Trends<" in html
    traces = html.index('data-view="traces"')
    trends = html.index('data-view="trends"')
    audit = html.index('data-view="audit"')
    assert traces < trends < audit


def test_trends_pane_has_controls_and_required_hooks(html):
    for element_id in (
        "trends-pane",
        "trends-note",
        "trends-readonly",
        "trends-range",
        "trends-group",
        "trends-metric",
        "trends-refresh",
        "trends-scroll",
        "trends-caveat",
        "trends-summary",
        "trends-completed",
        "trends-failed",
        "trends-events",
        "trends-cost",
        "trends-tokens",
        "trends-state",
        "trends-chart-card",
        "trends-chart",
        "trends-chart-title",
        "trends-chart-note",
        "trends-chart-scope",
        "trends-legend",
        "trends-table-card",
        "trends-table-body",
    ):
        assert f'id="{element_id}"' in html, f"missing #{element_id}"

    for value in ("24h", "7d", "30d"):
        assert f'value="{value}"' in html
    for value in ("actor", "harness", "project"):
        assert f'value="{value}"' in html
    for value in (
        "tasks_completed",
        "tasks_failed",
        "cost_usd",
        "tokens",
    ):
        assert f'value="{value}"' in html


def test_trends_fetches_api_with_range_bucket_and_group(html):
    assert "function trendsUrl" in html
    assert '"/api/trends?' in html
    assert '"since="' in html
    assert '"until="' in html
    assert '"bucket="' in html
    assert '"group_by="' in html
    assert "function loadTrends" in html
    assert "api.get(trendsUrl())" in html
    # Load on tab entry and any control change; no background trend polling.
    assert "if (enteringTrends) loadTrends();" in html
    assert "state.trendsRange = event.target.value" in html
    assert "state.trendsGroup = event.target.value" in html
    assert "state.trendsMetric = event.target.value" in html


def test_trends_renders_inline_svg_chart_legend_and_table(html):
    assert 'class="trends-chart-svg"' in html
    assert "createElementNS" in html
    assert "function renderTrendChart" in html
    assert "function renderTrendLegend" in html
    assert "function renderTrendTable" in html
    assert 'class="trends-legend"' in html
    assert "trends-total-row" in html
    assert "TREND_MAX_CHART_SERIES" in html
    assert "tokens_in" in html and "tokens_out" in html


def test_trends_cost_is_labeled_reported_not_billing(html):
    assert "harness-reported" in html
    assert "not billing" in html
    assert "reported cost" in html
    # The view must not invent pricing; the cost summary is only reported usage.
    assert "no pricing is invented" in html


def test_trends_empty_loading_error_and_read_only_states(html):
    assert "Loading trends…" in html
    assert "No activity in this range." in html
    assert "Trends unavailable on this server" in html
    assert "Trends failed to load: " in html
    assert "read-only" in html
    assert "error.status === 404" in html
    assert "error.status === 405" in html
    assert "error.status === 503" in html


def test_trends_has_no_external_scripts_or_cdn(html):
    assert "<script src=" not in html
    assert "cdn." not in html.lower()
    assert "unpkg" not in html.lower()
    assert "jsdelivr" not in html.lower()


def test_api_trends_contract_used_by_the_view(spine_client):
    _seed_events(spine_client)
    response = spine_client.get(
        "/api/trends?since=2026-12-01T00:00:00Z&until=2026-12-01T23:59:59Z"
        "&bucket=hour&group_by=actor"
    )
    assert response.status_code == 200, response.text
    payload = response.json()
    assert payload["bucket"] == "hour"
    assert payload["group_by"] == "actor"
    assert payload["buckets"]
    assert payload["series"]
    assert set(payload["totals"]) >= {
        "tasks_completed",
        "tasks_failed",
        "events",
        "tokens_in",
        "tokens_out",
        "cost_usd",
    }
    by_key = {series["key"]: series for series in payload["series"]}
    assert by_key["alice"]["totals"]["tasks_completed"] == 1
    assert by_key["bob"]["totals"]["tasks_failed"] == 1
    assert by_key["alice"]["totals"]["cost_usd"] == pytest.approx(0.012)
    assert payload["totals"]["events"] == 4
    # Every series has one point per shared bucket.
    assert all(
        len(item["points"]) == len(payload["buckets"]) for item in payload["series"]
    )
