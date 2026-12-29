"""Run via a Game Assets Python environment, passing the installed host start script."""
import asyncio
import base64
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import sys
import tempfile
import time

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

ROOT = Path(__file__).resolve().parents[1]


def content(response):
    assert not response.isError, response.content
    return response.structuredContent or json.loads(response.content[0].text)


async def test(m, home):
    await m.initialize()
    names = {t.name for t in (await m.list_tools()).tools}
    assert {"textureforge_vfx", "textureforge_vfx_view", "textureforge_register", "textureforge_studio"} <= names

    async def call(tool, **kw):
        return content(await m.call_tool(tool, kw))

    async def vfx(op, **kw):
        return await call("textureforge_vfx", operation=op, **kw)

    async def poll(job):
        deadline = time.monotonic() + 120
        while time.monotonic() < deadline:
            data = await call("job_status", job=job)
            if data["status"] not in ("queued", "running"):
                return data
            await asyncio.sleep(.075)
        raise TimeoutError(job)

    schema = await vfx("schema")
    assert len(schema["generators"]) == 10 and schema["version"] == 1
    assert (await vfx("list", limit=50))["count"] == 50
    assert (await vfx("list", query="лЕдНИКА orb"))["items"][0]["id"] == "ice_orb"
    original = (await vfx("inspect", preset="ice_orb"))["recipe"]
    assert schema["example"] == original
    assert (await vfx("validate", recipe=original))["valid"]
    for kw in [{"preset": "../ice_orb"}, {"preset": "ice_orb", "recipe": original},
               {"preset": "ice_orb", "changes": {"path": "/tmp"}},
               {"recipe": original, "changes": {"timeline": {"hold": -1}}}]:
        bad = await m.call_tool("textureforge_vfx", {"operation": "validate", **kw})
        assert bad.isError, bad
    first = await vfx("export", recipe=original, size=384)
    assert first["status"] == "queued"
    finished = await poll(first["job"])
    assert finished["status"] == "done", finished
    asset = finished["result"]["assets"][0]
    assert asset["rights"]["commercial_confirmed"]
    assert Path(asset["path"]).is_relative_to(home)
    assert asset["seed"] == original["seed"]
    for filename in schema["files"]:
        assert Path(asset["files"][filename]).stat().st_size
    if schema["preview"]:
        for kw in ({}, {"seconds": .77, "trajectory": True, "size": 270}):
            response = await m.call_tool("textureforge_vfx_view", dict(asset=asset["id"], **kw))
            assert not response.isError, response.content
            png = base64.b64decode(response.content[1].data)
            assert png.startswith(b"\x89PNG") and int.from_bytes(png[16:20], "big") == kw.get("size", 384)
        assert (await m.call_tool("textureforge_vfx_view", dict(asset=asset["id"], seconds=119))).isError
    found = await call("search_assets", query="glacier", mode="text", kind="vfx", local_only=True)
    assert asset["id"] in json.dumps(found), found
    second = await vfx("export", asset=asset["id"], changes={"timeline": {"flight": 0.0}, "color": "#206D82"},
                       count=3, quality="mobile", preview=False, background=False)
    assert second["status"] == "done", second
    variants = second["result"]["assets"]
    assert [a["seed"] for a in variants] == list(range(original["seed"], original["seed"]+3))
    assert len({hashlib.sha256(Path(a["files"]["field.png"]).read_bytes()).digest() for a in variants}) == 3
    assert all(a["dependencies"] == [asset["id"]] and a["technical"]["quality"] == "mobile" for a in variants)
    recipe = (await vfx("inspect", asset=variants[0]["id"]))["recipe"]
    assert recipe["timeline"] == dict(original["timeline"], flight=0.0)
    assert recipe["color"] == "#206D82" and recipe["quality"] == "mobile"
    assert (await vfx("inspect", asset=asset["id"]))["recipe"] == original
    await call("textureforge_register", asset=variants[0]["id"], game_object="Studio ward")
    queued = await vfx("export", preset="ice_orb", count=12, quality="cinematic")
    await call("job_status", job=queued["job"], action="cancel")
    assert (await poll(queued["job"]))["status"] == "cancelled"
    with sqlite3.connect(home / "catalog.sqlite") as db:
        assert db.execute("select count(*) from assets where kind='vfx'").fetchone()[0] == 4
    assert len(list((home / "derived").glob("tf-vfx-*"))) == 4
    path = Path(asset["files"]["particles.json"])
    assert path.is_relative_to(home)
    path.write_bytes(path.read_bytes() + b" ")
    bad = await m.call_tool("textureforge_vfx", {"operation": "inspect", "asset": variants[0]["id"]})
    assert bad.isError and "changed" in bad.content[0].text
    print("VFX MCP passed: schema, 50 presets, RU search, validation, queued export, preview =", schema["preview"],
          "catalog, variants, inheritance, registration, cancellation and parent tamper detection")


async def main():
    with tempfile.TemporaryDirectory(prefix="vfx-mcp-") as directory:
        home = Path(directory).resolve()
        env = dict(os.environ, GAME_ASSETS_HOME=str(home), GAME_ASSETS_PROJECT=str(home / "project"),
                   TEXTUREFORGE_CLI=str(ROOT / "bin/textureforge"))
        params = StdioServerParameters(command=str(Path(sys.argv[1]).resolve()), env=env)
        async with stdio_client(params) as (r, w), ClientSession(r, w) as m:
            await test(m, home)


if __name__ == "__main__":
    asyncio.run(main())
