from __future__ import annotations

import sqlite3

import pytest

from patchbay import db, normalize, settings_view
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


def test_merging_a_duplicate_device_keeps_the_stored_port_kind():
    conn = _conn()
    librenms = db.upsert_device(conn, name="ap-office", source="librenms", role="ap")
    db.upsert_interface(conn, device_id=librenms, name="eth0.1", source="librenms")
    omada = db.upsert_device(conn, name="AP-Office", source="omada", role="ap")
    db.upsert_interface(conn, device_id=omada, name="eth0.1", source="omada",
                        port_kind="physical")
    normalize.normalize(conn)
    row = conn.execute("SELECT * FROM interfaces WHERE name = 'eth0.1'").fetchone()
    assert interface_kind(row) == "physical"
    conn.close()


def test_save_port_kinds_updates_existing_ports_without_liveness():
    conn = _conn()
    dev = db.upsert_device(conn, name="ap-office", source="librenms", role="ap")
    db.upsert_interface(conn, device_id=dev, name="eth0.2", source="librenms")
    conn.execute("UPDATE interfaces SET last_seen = 1")
    db.save_port_kinds(conn, source="omada", rows=[("ap-office", "eth0.2", "physical"),
                                                    ("ap-office", "missing", "physical")])
    row = conn.execute("SELECT * FROM interfaces WHERE name = 'eth0.2'").fetchone()
    assert interface_kind(row) == "physical"
    assert row["last_seen"] == 1
    conn.close()


def test_stored_port_kind_is_validated():
    conn = _conn()
    dev = db.upsert_device(conn, name="ap-office", source="test", role="ap")
    with pytest.raises(ValueError, match="port_kind"):
        db.upsert_interface(conn, device_id=dev, name="eth0.2", source="test",
                            port_kind="bogus")
    conn.close()
