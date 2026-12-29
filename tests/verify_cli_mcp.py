#!/usr/bin/env python3
"""End-to-end verification of FullSilk app, CLI, Unix socket IPC, themes, and MCP server."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP_BIN = ROOT / "FullSilk.app" / "Contents" / "MacOS" / "FullSilk"
CLI_BIN = ROOT / "bin" / "fullsilk"
PLAYGROUND = ROOT / "examples" / "Playground.md"


def run_cli(args, env, stdin_data=None, expect_ok=True):
    p = subprocess.run(
        [str(CLI_BIN)] + args,
        env=env,
        input=stdin_data,
        capture_output=True,
        text=True,
        timeout=15,
    )
    if expect_ok and p.returncode != 0:
        raise AssertionError(f"CLI {args} failed ({p.returncode}): stderr={p.stderr!r} stdout={p.stdout!r}")
    if not expect_ok and p.returncode == 0:
        raise AssertionError(f"CLI {args} unexpectedly succeeded: stdout={p.stdout!r}")
    return p


def wait_for_socket(sock_path: Path, timeout: float = 8.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if sock_path.exists():
            time.sleep(0.15)
            return
        time.sleep(0.05)
    raise AssertionError(f"Timed out waiting for agent socket {sock_path}")


def test_version_and_help():
    p = run_cli(["--version"], os.environ.copy())
    assert p.stdout.strip() == "0.5.0", f"Unexpected version: {p.stdout!r}"
    h = run_cli(["--help"], os.environ.copy())
    assert "theme-preview" in h.stdout and "mcp" in h.stdout
    print("[PASS] CLI --version and --help")


def test_read_only_mode():
    with tempfile.TemporaryDirectory(prefix="fb-ro-") as tmp:
        tmp_path = Path(tmp)
        sock = tmp_path / "agent.sock"
        doc_copy = tmp_path / "Playground.md"
        shutil.copyfile(PLAYGROUND, doc_copy)

        env = os.environ.copy()
        env["FULLBLEED_TEST"] = "1"
        env["FULLBLEED_TEST_ACCESS"] = "1"
        env["FULLBLEED_SOCKET"] = str(sock)

        proc = subprocess.Popen([str(APP_BIN), str(doc_copy)], env=env)
        try:
            wait_for_socket(sock)
            lst = json.loads(run_cli(["list"], env).stdout)
            assert len(lst["tabs"]) == 1
            assert lst["tabs"][0]["name"] == "Playground.md"

            rd = json.loads(run_cli(["read"], env).stdout)
            assert "Playground" in rd["text"] or len(rd["text"]) > 100
            assert rd["revision"]

            th = json.loads(run_cli(["themes"], env).stdout)
            names = [t["name"] for t in th["themes"]]
            assert "Light" in names and "Dark" in names
            assert len(names) >= 20, f"Expected bundled gallery themes, got {len(names)}"

            prev = json.loads(run_cli(["theme-preview", "--base", "Dark"], env).stdout)
            assert len(prev["contrast"]) == 34

            # Mutating command must fail in Read Only mode
            bad = run_cli(["new"], env, expect_ok=False)
            assert "Read only" in bad.stderr
            print("[PASS] Live app Read Only mode (list, read, themes, 34 WCAG checks, write blocked)")
        finally:
            proc.terminate()
            proc.wait(timeout=5)


def test_read_edit_and_mcp():
    with tempfile.TemporaryDirectory(prefix="fb-rw-") as tmp:
        tmp_path = Path(tmp)
        sock = tmp_path / "agent.sock"
        doc_copy = tmp_path / "Playground.md"
        shutil.copyfile(PLAYGROUND, doc_copy)
        orig_disk = doc_copy.read_text()

        env = os.environ.copy()
        env["FULLBLEED_TEST"] = "1"
        env["FULLBLEED_TEST_ACCESS"] = "2"
        env["FULLBLEED_SOCKET"] = str(sock)

        proc = subprocess.Popen([str(APP_BIN), str(doc_copy)], env=env)
        try:
            wait_for_socket(sock)

            rd = json.loads(run_cli(["read"], env).stdout)
            rev1 = rd["revision"]

            # Append via --stdin
            app = json.loads(run_cli(["append", "--revision", rev1, "--stdin"], env, stdin_data="\n## Silk Notes\n").stdout)
            rev2 = app["revision"]
            assert rev2 != rev1

            # Stale revision must fail
            stale = run_cli(["append", "--revision", rev1, "--text", "oops"], env, expect_ok=False)
            assert "Stale revision" in stale.stderr

            # Replace unique passage
            rep = json.loads(
                run_cli(
                    ["replace", "--revision", rev2, "--find", "## Silk Notes", "--text", "## Silk Rewrite Notes"],
                    env,
                ).stdout
            )
            assert rep["revision"] != rev2

            rd2 = json.loads(run_cli(["read"], env).stdout)
            assert "## Silk Rewrite Notes" in rd2["text"]
            assert rd2["dirty"] is True
            # Disk file must stay untouched
            assert doc_copy.read_text() == orig_disk

            # New tab & activate
            nw = json.loads(run_cli(["new"], env).stdout)
            lst = json.loads(run_cli(["list"], env).stdout)
            assert len(lst["tabs"]) == 2
            assert lst["active"] == nw["id"]
            act = json.loads(run_cli(["activate", str(rd["id"])], env).stdout)
            assert act["id"] == rd["id"]

            # Theme create, duplicate rejection, bad hex rejection, use, and pair validation
            custom_name = f"SilkTestTheme{int(time.time()) % 100000}"
            created = json.loads(
                run_cli(
                    ["theme-create", "--name", custom_name, "--base", "Dark", "--colors", '{"accent":"#ff6699"}'],
                    env,
                ).stdout
            )
            assert created["palette"]["name"] == custom_name
            assert created["palette"]["accent"] == "#ff6699"
            assert len(created["contrast"]) == 34
            # Duplicate name must fail
            run_cli(["theme-create", "--name", custom_name, "--base", "Dark"], env, expect_ok=False)
            # Invalid color must fail
            run_cli(["theme-create", "--name", custom_name + "Bad", "--base", "Dark", "--colors", '{"accent":"nothex"}'], env, expect_ok=False)
            # Path traversal theme name must fail
            run_cli(["theme-create", "--name", "../escape", "--base", "Dark"], env, expect_ok=False)
            # Switch active theme to custom theme
            used = json.loads(run_cli(["theme-use", "--name", custom_name], env).stdout)
            assert used["appearance"] == custom_name
            # Pair dark theme into light slot must fail
            run_cli(["theme-pair", "--light", "Dark", "--dark", "Dark"], env, expect_ok=False)
            # Valid pair restores System mode
            pair = json.loads(run_cli(["theme-pair", "--light", "Light", "--dark", "Dark"], env).stdout)
            assert pair["appearance"] == "System"

            # Clean up test theme file from TestThemes dir
            test_theme_file = Path.home() / "Library" / "Application Support" / "FullSilk" / "TestThemes" / f"{custom_name}.json"
            if test_theme_file.exists():
                test_theme_file.unlink()

            # Replace non-unique passage must fail
            rd_cur = json.loads(run_cli(["read"], env).stdout)
            run_cli(["replace", "--revision", rd_cur["revision"], "--find", "the", "--text", "THE"], env, expect_ok=False)

            # MCP server (read-only: 4 tools, mutating call rejected)
            mcp_ro_in = "\n".join([
                json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-11-25"}}),
                json.dumps({"jsonrpc": "2.0", "id": 2, "method": "tools/list"}),
                json.dumps({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "fullsilk_list", "arguments": {}}}),
                json.dumps({"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "fullsilk_new", "arguments": {}}}),
            ]) + "\n"
            mcp_ro = run_cli(["mcp"], env, stdin_data=mcp_ro_in)
            ro_lines = [json.loads(line) for line in mcp_ro.stdout.strip().splitlines()]
            assert len(ro_lines) == 4
            assert ro_lines[0]["result"]["serverInfo"]["version"] == "0.5.0"
            assert len(ro_lines[1]["result"]["tools"]) == 4
            assert ro_lines[2]["result"]["isError"] is False
            assert ("error" in ro_lines[3]) or (ro_lines[3].get("result", {}).get("isError") is True)

            # MCP server (--edit: 11 tools, live mutating tool calls)
            mcp_rw_in = "\n".join([
                json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-11-25"}}),
                json.dumps({"jsonrpc": "2.0", "id": 2, "method": "tools/list"}),
                json.dumps({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "fullsilk_themes", "arguments": {}}}),
                json.dumps({"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "fullsilk_new", "arguments": {}}}),
                json.dumps({"jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": {"name": "fullsilk_theme_preview", "arguments": {"base": "Light"}}}),
            ]) + "\n"
            mcp_rw = run_cli(["mcp", "--edit"], env, stdin_data=mcp_rw_in)
            rw_lines = [json.loads(line) for line in mcp_rw.stdout.strip().splitlines()]
            assert len(rw_lines[1]["result"]["tools"]) == 11
            assert rw_lines[2]["result"]["isError"] is False
            assert rw_lines[3]["result"]["isError"] is False
            assert rw_lines[4]["result"]["isError"] is False

            # CLI open validation rejects non-markdown / missing files
            run_cli(["open", "/tmp/definitely-does-not-exist-xyz.md"], env, expect_ok=False)

            print("[PASS] Live app Read & Edit mode + Custom themes + Full write + MCP stdio server (4 RO / 11 RW tools)")
        finally:
            proc.terminate()
            proc.wait(timeout=5)


if __name__ == "__main__":
    test_version_and_help()
    test_read_only_mode()
    test_read_edit_and_mcp()
    print("ALL END-TO-END TESTS PASSED!")
