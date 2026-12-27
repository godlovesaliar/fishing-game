# MakeHuman data

The angler's body is built from the MakeHuman base mesh (`../build_angler.py`, `../angler_core.py`).
Everything in this folder is CC0 1.0 (public domain), copied unchanged from:

- https://github.com/makehumancommunity/mpfb2 (`src/mpfb/data`): `base.obj`, the body-shape
  targets in `targets/`, the Mixamo rig and weights, and `face_sets.json` (which faces are lips, eyelids and scalp, from its `uv_layers`)
- https://github.com/makehumancommunity/makehuman (`makehuman/data/eyes`): the eye mesh and its texture
- the same repository (`makehuman/data/targets`): `caucasian-male-old` and the eye, nose, mouth, cheek, chin, brow and head
  targets in `targets/` that shape the anglers' and the shop owners' faces (gzipped here; each file's header states CC0)

See `LICENSE.ASSETS.md` in mpfb2 and the headers of the eye files for the CC0 statements.
