"""Offline rigid bodies for Combat Studio. Invoked with one compiler-validated JSON track.

The local Physika environment is isolated from the editor, CLI and agent host. No
file paths are accepted in recipes. Coordinates are Z-up here, Y-up in the clip.
"""
import base64
import itertools
import json
import math
from pathlib import Path
import struct
import sys
import tempfile

import numpy as np
import physika as pk


def plane_cells(rng, n):
    """Clip the circular slab in the nearest-site half-spaces of its seeds."""
    tau = math.tau
    disk = np.array([(math.cos(i*tau/48), math.sin(i*tau/48)) for i in range(48)])
    angles = np.arange(n)*2.39996323+rng.uniform(-.28, .28, n)
    sites = np.sqrt((np.arange(n)+.4)/n)[:,None]*np.column_stack((np.cos(angles),np.sin(angles)))
    for i, site in enumerate(sites):
        polygon = disk
        for j, other in enumerate(sites):
            if i == j:
                continue
            d = (polygon - .5*(site+other)) @ (other-site)
            corners = []
            for k, point in enumerate(polygon):
                if (d[k-1] <= 0) != (d[k] <= 0):
                    corners.append(point + (polygon[k-1]-point)*(d[k]/(d[k]-d[k-1])))
                if d[k] <= 0:
                    corners.append(point)
            polygon = np.asarray(corners)
        yield polygon


def spherical_cells(rng, n):
    """A sphere's Voronoi vertices are the two normals of each triple of sites.
    Keep the outward normals of supporting planes and sort around each site's tangent.
    """
    z = 1 - 2*(np.arange(n)+.5)/n
    angle = np.arange(n)*2.39996323+rng.uniform(-.16, .16, n)
    r = np.sqrt(1-z*z)
    sites = np.column_stack((r*np.cos(angle), r*np.sin(angle), z))
    keys = np.asarray(list(itertools.combinations(range(n),3)))
    a,b,c = (sites[keys[:,k]] for k in range(3))
    normals = np.cross(b-a,c-a)
    normals /= np.linalg.norm(normals,axis=1)[:,None]
    normals *= np.sign((normals*a).sum(axis=1))[:,None]
    winners = np.max(normals@sites.T,axis=1) <= (normals*a).sum(axis=1)+1e-8
    for i, axis in enumerate(sites):
        corners = normals[winners & np.any(keys==i,axis=1)]
        x = np.cross(axis,[0.,0.,1.])
        y = np.cross(axis,x)
        yield corners[np.argsort(np.arctan2(corners@y,corners@x))]


def pieces(t, rng):
    n, radius, width, height = (t[k] for k in ("count", "radius", "width", "height"))
    if t["form"] == "shell":
        for boundary in spherical_cells(rng,n):
            verts = np.vstack((boundary*radius,boundary*(radius-width)))
            verts[:,2] += height
            yield verts
        return
    if t["form"] == "halo":
        ang = (np.arange(n)+rng.uniform(-.22,.22,n))*math.tau/n
        edge = np.column_stack((np.cos(ang),np.sin(ang)))
        cells = (np.array([edge[i-1],edge[i],edge[i]*t["hollow"],edge[i-1]*t["hollow"]]) for i in range(n))
    else:
        cells = plane_cells(rng,n)
    for boundary in cells:
        m = len(boundary)
        bottom = np.column_stack((boundary*radius,np.full(m,height+.003)))
        top = bottom.copy()
        top[:,2] += width*rng.uniform(.85,1.12)
        yield np.vstack((top,bottom))


def faces_of(local):
    m = len(local)//2
    faces = []
    for i in range(1,m-1):
        faces.extend(((0,i,i+1),(m,m+i+1,m+i)))
    for i in range(m):
        j = (i+1)%m
        faces.extend(((i,j,m+i),(j,m+j,m+i)))
    for i,(a,b,c) in enumerate(faces):
        if np.cross(local[b]-local[a],local[c]-local[a])@local[a] < 0:
            faces[i] = (a,c,b)
    return np.asarray(faces,dtype=np.uint32)


def bake(t):
    rng = np.random.default_rng(t["seed"])
    fps = 60
    frames = 1+math.ceil(t["duration"]*(1-t["split"])*fps)
    scene = pk.Scene(fps=fps,gravity=(0.,0.,-t["gravity"]),substeps=8,iterations=12)
    stone = pk.Material(friction=.67,restitution=t["bounce"])
    scene.box("Floor",(80.,80.,.4),static=True,position=(0.,0.,-.2),material=stone)
    bodies = {}
    for i, raw in enumerate(pieces(t,rng)):
        name = "cell_%02d" % i
        center = raw.mean(axis=0)
        local = (raw-center)*(1-t["gap"])
        triangles = faces_of(local)
        if len(local)<6 or len(local)>128 or not np.isfinite(local).all():
            raise ValueError("Degenerate fracture cell")
        a,b,c = (local[triangles[:,k]] for k in range(3))
        volume = np.abs((np.cross(a,b)*c).sum(axis=1)).sum()/6
        direction = center-np.array([0.,0.,t["height"]])
        if t["form"] != "shell":
            direction[2] = 0
        direction /= max(np.linalg.norm(direction),1.e-7)
        speed = t["burst"]*rng.uniform(.72,1.25)
        velocity = speed*direction+rng.uniform(-.21,.21,3)
        velocity[2] += t["lift"]*rng.uniform(.65,1.35)
        scene.mesh(name,local,triangles,position=center,mass=max(.01,volume*720),material=stone,
                   velocity=velocity,angular_velocity=rng.uniform(-1,1,3)*t["spin"])
        bodies[name] = local,triangles
    with tempfile.TemporaryDirectory(prefix="tf-break-") as directory:
        take = scene.bake(str(Path(directory)/"impact.vsim"),frames=frames,threads=1)
        poses = [take.poses(frame) for frame in take.ticks()]
        by_name = {name:(key,verts,faces) for key,(name,verts,faces) in take.meshes() if name!="Floor"}
        if set(bodies)!=set(by_name) or not 2<=len(poses)<=182:
            raise ValueError("Physics bake lost bodies or samples")
        data = bytearray(struct.pack("<4sHH",b"TFR1",len(bodies),len(poses)))
        def xyz(v):
            return float(v[0]),float(v[2]),-float(v[1])
        for name in sorted(bodies):
            key,vertices,faces = by_name[name]
            data.extend(struct.pack("<HH",len(vertices),len(faces)))
            for vertex in vertices:
                data.extend(struct.pack("<3f",*xyz(vertex)))
            for a,b,c in faces:
                if np.cross(vertices[b]-vertices[a],vertices[c]-vertices[a])@vertices[a]<0:
                    b,c = c,b
                data.extend(struct.pack("<3H",a,b,c))
            for pose in poses:
                pos,rot = pose[key]
                if not np.isfinite(pos).all() or abs(np.linalg.norm(rot)-1)>.001:
                    raise ValueError("Invalid rigid body pose")
                data.extend(struct.pack("<7f",*xyz(pos),*xyz(rot),float(rot[3])))
        return bytes(data)


if __name__ == "__main__":
    sys.stdout.write(base64.b64encode(bake(json.load(sys.stdin))).decode("ascii"))
