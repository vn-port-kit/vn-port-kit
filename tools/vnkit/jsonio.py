"""Project JSON must have unambiguous keys at every nesting level."""

import json


def _unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate JSON key: {key!r}")
        result[key] = value
    return result


def loads(data):
    return json.loads(data, object_pairs_hook=_unique)
