"""Round trip through an installed Game Assets MCP. Run in its Python environment."""
import asyncio
import base64
import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

ROOT = Path(__file__).resolve().parents[1]


async def test(m, home):
    await m.initialize()
    names = {t.name for t in (await m.list_tools()).tools}
    assert {"textureforge_library", "textureforge_studio", "textureforge_studio_view", "textureforge_register", "job_status"} <= names

    async def call(tool, **kw):
        r = await m.call_tool(tool, kw)
        assert not r.isError, r.content[0].text
        return r.structuredContent or json.loads(r.content[0].text)

    async def studio(operation, background=False, **kw):
        d = await call("textureforge_studio", operation=operation, background=background, **kw)
        if background:
            assert d["status"] == "queued"
            for _ in range(600):
                d = await call("job_status", job=d["job"])
                if d["status"] not in ("queued", "running"):
                    break
                await asyncio.sleep(.2)
        assert d["status"] == "done", d
        return d["result"]

    selection = await call("textureforge_library", query="FLIGHT ПЕРЬЯ", category="feather", language="en")
    assert selection["total"] == 1 and selection["next_offset"] is None
    flight = selection["items"][0]
    assert flight["id"] == "wild_feather_flight" and flight["generator"] == "feather"
    seen = []
    offset = 0
    while offset is not None:
        page = await call("textureforge_library", limit=37, offset=offset)
        assert page["total"] == 150
        offset = page["next_offset"]
        seen.extend(r["id"] for r in page["items"])
    assert len(set(seen)) == len(seen) == 150
    generated = await call("textureforge_generate", material=flight["id"], size=256, language="en")
    assert generated["status"] == "done", generated
    feather = generated["result"]
    assert feather["seed"] == flight["seed"] and Path(feather["maps"]["normal"]).exists()
    preview = await m.call_tool("textureforge_preview", dict(asset=feather["id"]))
    assert not preview.isError and preview.content[1].type == "image"
    print("PASS Material Library MCP: 150 distinct IDs, bilingual selection, generated feather and preview")
    schema = await call("textureforge_studio", operation="schema")
    found = await studio("inspect", part="shield", size=128)
    assert found["parts"][0]["id"] == "shield"
    hit = (await studio("probe", rays=schema["probe"]))["hits"][0]
    assert hit["hit"] and hit["part"] == "shield"
    edits = schema["edits_example"]
    edits[-1]["layer"]["points"] = [hit["point"]]
    e = await studio("edit", edits=edits, size=96)
    source = Path(e["project"])
    before = source.read_bytes()
    baked = await studio("export", background=True, asset=e["id"], variant="dawn", size=128,
                         masks=True, render=True, light="game")
    assert baked["surfaces"] == 6 and baked["inputs"] == [e["id"]]
    assert baked["rights"]["commercial_confirmed"]
    for kw in ({}, dict(part="shield", layer="seal"), dict(part="rim", channel="normal")):
        result = await m.call_tool("textureforge_studio_view", dict(asset=baked["id"], variant="dawn", **kw))
        assert not result.isError and result.content[1].type == "image", result.content[0].text
        data = base64.b64decode(result.content[1].data)
        assert data[:8] == b"\x89PNG\r\n\x1a\n"
        assert hashlib.sha256(data).hexdigest() == json.loads(result.content[0].text)["sha256"]
    assert source.read_bytes() == before and not (source.parent.parent / "kit.json").exists()
    await call("textureforge_register", asset=baked["id"], game_object="Studio shield")
    assert any((home / "receipts").rglob("*.json")) or any((home / "receipts").rglob("*.md"))
    changed = await studio("edit", asset=baked["id"], edits=[
        dict(op="material", id="new", clone="bronze", changes={"color": "#a64a10"}),
        dict(op="bind", variant="dawn", part="rim", material="new"),
        dict(op="layer", part="shield", layer={"id": "seal", "enabled": False}),
        dict(op="move", part="shield", id="seal", index=0)])
    info = await studio("inspect", asset=changed["id"], part="shield")
    assert not info["parts"][0]["layers"][0]["enabled"]
    for bad in [dict(op="material", id="new", preset="../silver"),
                dict(op="material", id="blue", changes={"file": "/dev/null"}),
                dict(op="bind", part="unknown", material="blue"),
                dict(op="layer", part="shield", layer=dict(id="star", kind="decal", file="x.png")),
                dict(op="move", part="shield", id="seal", index=-1)]:
        r = await call("textureforge_studio", operation="edit", asset=e["id"], background=False, edits=[bad])
        assert r["status"] == "failed", r
    job = await call("textureforge_studio", operation="export", render=True, size=1024)
    for _ in range(100):
        if (await call("job_status", job=job["job"]))["status"] == "running":
            break
        await asyncio.sleep(.03)
    await call("job_status", job=job["job"], action="cancel")
    for _ in range(60):
        d = await call("job_status", job=job["job"])
        if d["status"] == "cancelled":
            break
        await asyncio.sleep(.1)
    assert d["status"] == "cancelled", d
    assert source.is_relative_to(home.resolve())
    source.write_bytes(before + b" ")
    result = await m.call_tool("textureforge_studio_view", dict(asset=baked["id"], variant="dawn"))
    assert result.isError and "changed" in result.content[0].text
    print("MCP passed: inspect, probe, edit, bake, render, layer mask, register, cancel, stale parent, unsafe edit")


async def main():
    with tempfile.TemporaryDirectory(prefix="studio-mcp-") as tmp:
        env = dict(os.environ, GAME_ASSETS_HOME=tmp, TEXTUREFORGE_CLI=str(ROOT / "bin/textureforge"))
        proc = StdioServerParameters(command=str(Path(sys.argv[1]).resolve()), env=env)
        async with stdio_client(proc) as (r, w), ClientSession(r, w) as m:
            await test(m, Path(tmp))


if __name__ == "__main__":
    asyncio.run(main())
