# vnkit tools

Python 3.11+ (standard library only at runtime) tooling for VN Port Kit.

- `vnkit build-kirikiri` — compile KiriKiri/KAG scenario sources into `.vns` IR,
  text tables and an asset manifest.
- `vnkit pack-xp3` / `extract-xp3` — pack or unpack standard (unencrypted) XP3
  archives, including archives compressed with zlib.
- `vnkit text export-csv` / `import-csv` — translation workbench for text tables.
- `vnkit validate-ir` — check compiled `.vns` scripts for structural errors.

Run through `uv` from the repository root:

```bash
uv run --project tools vnkit --help
uv run --project tools pytest
```

See `docs/ADAPTERS.md` for the KAG subset, IR format and how to add adapters.
