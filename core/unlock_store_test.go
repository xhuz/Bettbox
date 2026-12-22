package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestUnlockStore(t *testing.T) {
	var store unlockDatabase
	dir := t.TempDir()
	store.init(dir)
	defer store.init("")
	run := func(op, profile string, entries unlockResults) unlockResults {
		t.Helper()
		data, err := store.run(unlockRequest{Op: op, Profile: profile, Entries: entries})
		if err != nil {
			t.Fatal(err)
		}
		return data
	}
	zero := 0
	entries := unlockResults{"节点": {"netflix": {Status: "unlocked", Region: "JP", Latency: &zero}}}
	run("write", "a", entries)
	run("write", "a", unlockResults{"节点": {"youtube": {Status: "blocked"}}, "other": {"claude": {Status: "failed"}}})
	run("write", "b", unlockResults{"节点": {"netflix": {Status: "limited", CheckedAt: 123}}})
	store.init(dir)
	a := run("load", "a", nil)
	if r := a["节点"]["netflix"]; r.Region != "JP" || r.Latency == nil || *r.Latency != 0 || r.CheckedAt == 0 {
		t.Fatal(a)
	}
	if a["节点"]["youtube"].CheckedAt == 0 || a["other"]["claude"].Status != "failed" {
		t.Fatal(a)
	}
	if len(run("load", "c", entries)) != 0 {
		t.Fatal("load unexpectedly wrote entries")
	}
	run("delete", "a", nil)
	run("delete", "a", nil)
	if len(run("load", "a", nil)) != 0 {
		t.Fatal("profile survived deletion")
	}
	if r := run("load", "b", nil)["节点"]["netflix"]; r.Status != "limited" || r.CheckedAt != 123 {
		t.Fatal(r)
	}
	if _, err := os.Stat(filepath.Join(dir, "unlock.db")); err != nil {
		t.Fatal(err)
	}
}

func TestUnlockStoreRollback(t *testing.T) {
	var store unlockDatabase
	store.init(t.TempDir())
	defer store.init("")
	req := unlockRequest{Op: "write", Profile: "a", Entries: unlockResults{"node": {"bad": {}, "ok": {Status: "unlocked"}}}}
	if _, err := store.run(req); err == nil {
		t.Fatal("accepted invalid data")
	}
	req.Entries = unlockResults{"node": {"other": {Status: "blocked"}}}
	if _, err := store.run(req); err != nil {
		t.Fatal(err)
	}
	got, err := store.run(unlockRequest{Op: "load", Profile: "a"})
	if err != nil || len(got["node"]) != 1 || got["node"]["other"].Status != "blocked" {
		t.Fatal(got, err)
	}
}
