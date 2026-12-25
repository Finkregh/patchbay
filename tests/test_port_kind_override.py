from __future__ import annotations

import sqlite3

import pytest

from patchbay import db, settings_view
from patchbay.ports import interface_kind, port_kind


def _conn() -> sqlite3.Connection:
    conn = sqlite3.connect(":memory:")
    conn.row_factory = sqlite3.Row
    db.init(conn)
    return conn


def test_stored_port_kind_wins_over_the_name_rule():
    conn = _conn()
    dev = db.upsert_device(conn, name="ap-office", source="test", role="ap")
    db.upsert_interface(conn, device_id=dev, name="eth0.2", source="test")
    row = conn.execute("SELECT * FROM interfaces WHERE name = 'eth0.2'").fetchone()
    assert port_kind("eth0.2") == "vlan"
    assert interface_kind(row) == "vlan"

    db.upsert_interface(conn, device_id=dev, name="eth0.2", source="test",
                        port_kind="physical")
    row = conn.execute("SELECT * FROM interfaces WHERE name = 'eth0.2'").fetchone()
    assert interface_kind(row) == "physical"

    port = settings_view.lookup(conn, "ap-office")["ports"]
    assert [p["v"] for p in port] == ["eth0.2"]
    conn.close()


def test_stored_port_kind_is_validated():
    conn = _conn()
    dev = db.upsert_device(conn, name="ap-office", source="test", role="ap")
    with pytest.raises(ValueError, match="port_kind"):
        db.upsert_interface(conn, device_id=dev, name="eth0.2", source="test",
                            port_kind="bogus")
    conn.close()
