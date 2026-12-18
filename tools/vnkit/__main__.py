"""Allows `python -m vnkit ...` in addition to the `vnkit` console script."""

from .cli import main

if __name__ == "__main__":
    raise SystemExit(main())
