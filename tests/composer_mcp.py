"""Use an isolated catalogue and load the checkout's MCP adapter before the host's copy."""
import asyncio
import json
import os
from pathlib import Path
import sqlite3
import sys
import tempfile
import time

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

from vfx_mcp import ROOT, content, test as test_vfx


async def test(m, home):
    await m.initialize()
    assert "textureforge_compose" in {t.name for t in (await m.list_tools()).tools}

    async def call(op, **kwargs):
        return content(await m.call_tool("textureforge_compose", dict(operation=op, **kwargs)))

    async def poll(job):
        deadline = time.monotonic() + 120
        while time.monotonic() < deadline:
            status = content(await m.call_tool("job_status", dict(job=job)))
            if status["status"] not in ("queued", "running"):
                return status
            await asyncio.sleep(.075)
        raise TimeoutError(job)

    schema = await call("schema")
    assert schema["version"] == 1 and len(schema["shapes"]) == 7
    example = schema["examples"][0]
    inspected = await call("inspect", example=example)
    recipe = inspected.pop("recipe")
    assert recipe == json.loads((ROOT / "compositions" / (example + ".json")).read_bytes())
    assert await call("validate", recipe=recipe) == inspected
    manifest = await call("bake", example=example)
    assert len(manifest["layers"]) == inspected["enabled"]
    for kw in [dict(example="../path"), dict(recipe=dict(recipe, path="bad")), dict(recipe=recipe, example=example),
               dict(recipe=recipe, quality="mobile"), dict(recipe=dict(recipe, layers=[]))]:
        assert (await m.call_tool("textureforge_compose", dict(operation="validate", **kw))).isError
    job = await call("export", recipe=recipe, quality="mobile")
    assert job["status"] == "queued"
    finished = await poll(job["job"])
    assert finished["status"] == "done", finished
    asset = finished["result"]
    assert asset["rights"]["commercial_confirmed"] and Path(asset["path"]).is_relative_to(home)
    assert asset["technical"]["quality"] == "mobile"
    assert json.loads(Path(asset["path"]).read_bytes()) == manifest
    assert len(asset["files"]) == 2 + 4*inspected["effects"]
    assert all(Path(path).stat().st_size for path in asset["files"].values())
    assert (await call("inspect", asset=asset["id"]))["recipe"] == recipe
    assert (await m.call_tool("textureforge_vfx", dict(operation="inspect", asset=asset["id"]))).isError
    content(await m.call_tool("textureforge_register", dict(asset=asset["id"], game_object="Stage cue")))
    child = await call("export", asset=asset["id"], background=False)
    assert child["status"] == "done" and child["result"]["dependencies"] == [asset["id"]]
    assert child["result"]["technical"]["quality"] == "high"
    bad = await call("export", recipe=dict(recipe, layers=[]), background=False)
    assert bad["status"] == "failed"
    effect = next(layer for layer in recipe["layers"] if layer["shape"] == "effect")
    heavy = dict(recipe, layers=[dict(effect, id=f"mist_{i}") for i in range(32)])
    job = await call("export", recipe=heavy, quality="cinematic")
    content(await m.call_tool("job_status", dict(job=job["job"], action="cancel")))
    assert (await poll(job["job"]))["status"] == "cancelled"
    assert len(list((home / "derived").glob("tf-composer-*"))) == 2
    assert not list((home / "staging").glob("composer-*"))
    with sqlite3.connect(home / "catalog.sqlite") as db:
        assert db.execute("select count(*) from assets where id like 'local:tf-composer-%'").fetchone()[0] == 2
    field = Path(asset["files"][effect["id"] + "/field.png"])
    assert field.is_relative_to(home)
    field.write_bytes(field.read_bytes() + b" ")
    failed = await m.call_tool("textureforge_compose", dict(operation="inspect", asset=child["result"]["id"]))
    assert failed.isError and "changed" in failed.content[0].text
    print("PASS Composer MCP schema, inspect, validation, baking, queued and synchronous exports, "
          "registration, cancellation, failure cleanup and nested file integrity.")


async def isolated(suite):
    host = Path(sys.argv[1]).resolve()
    with tempfile.TemporaryDirectory(prefix="composer-mcp-") as directory:
        home = Path(directory).resolve()
        env = dict(os.environ, GAME_ASSETS_HOME=str(home), GAME_ASSETS_PROJECT=str(home / "project"),
                   TEXTUREFORGE_CLI=str(ROOT / "bin/textureforge"), PYTHONDONTWRITEBYTECODE="1")
        # Host code and environment remain untouched. Import this checkout's adapter for all dispatches.
        args = ["-c", "import sys, runpy; sys.path[:0] = sys.argv[1:]; runpy.run_module('server', run_name='__main__')",
                str(ROOT / "integrations/mcp"), str(host)]
        params = StdioServerParameters(command=sys.executable, args=args, cwd=host, env=env)
        async with stdio_client(params) as (r, w), ClientSession(r, w) as m:
            await suite(m, home)


async def main():
    # Both suites deliberately corrupt an exported file in their final test.
    await isolated(test_vfx)
    await isolated(test)


if __name__ == "__main__":
    asyncio.run(main())
