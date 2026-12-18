# vnkit tools

Python 3.11+ (standard library only at runtime) contract tooling for VN Port Kit.

- `vnkit port` — source inventory and [agent workflow](../docs/AGENT_WORKFLOW.md), including conversion, coverage, verification and optional export.
- `vnkit port --converter tools/build_title.py --preview --case buy` — run a focused development build with declared gaps.
- `vnkit port --record build/port/batch.json` — register research or results linked to the original revision.
- `vnkit audit --fidelity --json` — require a current export and check the evidence for each source unit.
- `vnkit audit --json` — cross-check a title's `VNConfig`, IR scripts, text tables,
  manifest, assets, speakers, UI overrides and plugin registrations.
- `vnkit validate-ir` — check `.vns` scripts for structural errors in isolation.
- `vnkit text export-csv` / `import-csv` — translation workbench for text tables.
- `vnkit pack-xp3` / `extract-xp3` — pack or unpack standard (unencrypted) XP3
  archives, including archives compressed with zlib.

There is no bundled engine adapter: each port ships its own reproducible build
script (see `AGENTS.md` and `docs/ADAPTERS.md`).

Run through `uv` from the repository root:

```bash
uv run --project tools vnkit --help
uv run --project tools pytest
```
