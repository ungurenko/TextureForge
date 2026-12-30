"""Cancellation contract for the optional Game Assets MCP adapter. No host install is needed."""
import importlib.util
import os
from pathlib import Path
import stat
import sys
import tempfile
import time
import types


def load_adapter(root):
    mcp = types.ModuleType("mcp")
    server = types.ModuleType("mcp.server")
    fastmcp = types.ModuleType("mcp.server.fastmcp")

    class Image:
        pass

    fastmcp.Image = Image
    server.fastmcp = fastmcp
    mcp.server = server
    sys.modules.setdefault("mcp", mcp)
    sys.modules.setdefault("mcp.server", server)
    sys.modules.setdefault("mcp.server.fastmcp", fastmcp)
    path = root / "integrations/mcp/textureforge.py"
    spec = importlib.util.spec_from_file_location("textureforge_cancel_test", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main():
    root = Path(__file__).resolve().parents[1]
    tf = load_adapter(root)
    with tempfile.TemporaryDirectory(prefix="tf-mcp-cancel-") as name:
        tmp = Path(name)
        pidfile = tmp / "child.pid"
        script = tmp / "slow-cli.py"
        script.write_text("#!/usr/bin/env python3\nimport os, pathlib, time\n"
                          "pathlib.Path(os.environ['TF_CHILD_PID']).write_text(str(os.getpid()))\n"
                          "time.sleep(30)\n")
        script.chmod(script.stat().st_mode | stat.S_IXUSR)
        os.environ["TF_CHILD_PID"] = str(pidfile)
        tf.cli = lambda: str(script)
        deadline = [time.monotonic() + 0.4]
        start = time.monotonic()
        try:
            tf.invoke(["slow"], cancelled=lambda _=True: time.monotonic() >= deadline[0], timeout=30)
            raise AssertionError("invoke ignored cancellation")
        except InterruptedError:
            pass
        assert time.monotonic() - start < 5, "invoke did not stop promptly"
        assert pidfile.is_file(), "child did not start"
        pid = int(pidfile.read_text())
        for _ in range(50):
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                break
            time.sleep(0.05)
        else:
            raise AssertionError("child process group survived cancellation")

    marker = lambda *_args: False
    seen = []
    tf.generate = lambda p, cancelled=None: seen.append(("generate", cancelled)) or {}
    tf.image_operation = lambda p, cancelled=None: seen.append(("image", cancelled)) or {}
    tf.family = lambda p, cancelled=None: seen.append(("family", cancelled)) or {}
    assert tf.execute({"action": "generate", "material": "silver"}, marker) == {}
    assert tf.execute({"action": "analyze", "asset": "x"}, marker) == {}
    assert tf.execute({"action": "family", "family": "order"}, marker) == {}
    assert tf.execute({"action": "variations", "material": "silver"}, marker) == {}
    assert seen == [("generate", marker), ("image", marker), ("family", marker), ("generate", marker)]
    print("PASS MCP material cancellation: subprocess group stopped, cleanup callback forwarded")


if __name__ == "__main__":
    main()
