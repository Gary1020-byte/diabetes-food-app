"""Minimal YAML-subset loader for NutriAccess AI configuration files.

The project prefers the Python standard library.  PyYAML is used when it is
installed, but the engine must never *require* it, so this module ships a
small parser for the YAML subset used by ``config/scoring_weights.yaml``:

* nested maps (indentation based)
* block lists (``- item``) and lists of maps
* inline lists ``[a, b]`` and inline lists of lists ``[[1, 2], [3, 4]]``
* scalars: quoted strings, numbers, ``true``/``false``, ``null``/``~``, bare strings
* ``#`` comments (outside quotes)

Anything outside that subset raises :class:`YamlError` instead of guessing.
"""

from __future__ import annotations

from typing import Any

try:  # pragma: no cover - depends on the environment
    import yaml as _pyyaml
except ImportError:  # pragma: no cover - the standard-library fallback is used
    _pyyaml = None


class YamlError(ValueError):
    """Raised when the configuration file cannot be parsed."""


def safe_load(text: str) -> Any:
    """Parse *text* as YAML (or the supported YAML subset)."""
    if _pyyaml is not None:
        try:
            return _pyyaml.safe_load(text)
        except Exception as exc:  # pragma: no cover - defensive
            raise YamlError(f"invalid YAML: {exc}") from exc
    return _mini_load(text)


def load_file(path: str) -> Any:
    """Read and parse a YAML file."""
    with open(path, "r", encoding="utf-8") as handle:
        return safe_load(handle.read())


# --------------------------------------------------------------------------- #
# standard-library fallback parser
# --------------------------------------------------------------------------- #
def _strip_comment(raw: str) -> str:
    out: list[str] = []
    quote: str | None = None
    for char in raw:
        if quote:
            out.append(char)
            if char == quote:
                quote = None
            continue
        if char in "\"'":
            quote = char
            out.append(char)
            continue
        if char == "#":
            break
        out.append(char)
    return "".join(out).rstrip()


def _tokenize(text: str) -> list[tuple[int, str]]:
    tokens: list[tuple[int, str]] = []
    for number, raw in enumerate(text.splitlines(), start=1):
        line = _strip_comment(raw)
        if not line.strip():
            continue
        indent = len(line) - len(line.lstrip(" "))
        tokens.append((indent, line.strip()))
    return tokens


def _split_top_level(text: str, separator: str = ",") -> list[str]:
    parts: list[str] = []
    depth = 0
    quote: str | None = None
    current: list[str] = []
    for char in text:
        if quote:
            current.append(char)
            if char == quote:
                quote = None
            continue
        if char in "\"'":
            quote = char
            current.append(char)
            continue
        if char in "[{":
            depth += 1
        elif char in "]}":
            depth -= 1
        if char == separator and depth == 0:
            parts.append("".join(current).strip())
            current = []
            continue
        current.append(char)
    tail = "".join(current).strip()
    if tail or parts:
        parts.append(tail)
    return [part for part in parts if part != ""]


def _parse_scalar(text: str) -> Any:
    value = text.strip()
    if value == "":
        return None
    if value.startswith("["):
        if not value.endswith("]"):
            raise YamlError(f"unterminated inline list: {text!r}")
        inner = value[1:-1].strip()
        if not inner:
            return []
        return [_parse_scalar(part) for part in _split_top_level(inner)]
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
        return value[1:-1]
    lowered = value.lower()
    if lowered in ("null", "~"):
        return None
    if lowered == "true":
        return True
    if lowered == "false":
        return False
    try:
        return int(value)
    except ValueError:
        pass
    try:
        return float(value)
    except ValueError:
        pass
    return value


def _split_key(text: str) -> tuple[str, str]:
    quote: str | None = None
    for index, char in enumerate(text):
        if quote:
            if char == quote:
                quote = None
            continue
        if char in "\"'":
            quote = char
            continue
        if char == ":":
            key = text[:index].strip()
            if len(key) >= 2 and key[0] == key[-1] and key[0] in "\"'":
                key = key[1:-1]
            return key, text[index + 1 :].strip()
    raise YamlError(f"expected 'key: value' but got: {text!r}")


def _parse_block(tokens: list[tuple[int, str]], index: int, indent: int) -> tuple[Any, int]:
    if index >= len(tokens):
        return None, index
    if tokens[index][1].startswith("- "):
        return _parse_list(tokens, index, indent)
    return _parse_map(tokens, index, indent)


def _parse_map(tokens: list[tuple[int, str]], index: int, indent: int) -> tuple[dict, int]:
    result: dict[str, Any] = {}
    while index < len(tokens):
        current_indent, text = tokens[index]
        if current_indent < indent:
            break
        if current_indent > indent:
            raise YamlError(f"unexpected indentation at {text!r}")
        if text.startswith("- "):
            break
        key, rest = _split_key(text)
        if rest == "":
            if index + 1 < len(tokens) and tokens[index + 1][0] > indent:
                value, index = _parse_block(tokens, index + 1, tokens[index + 1][0])
            else:
                value, index = None, index + 1
        else:
            value = _parse_scalar(rest)
            index += 1
        result[key] = value
    return result, index


def _parse_list(tokens: list[tuple[int, str]], index: int, indent: int) -> tuple[list, int]:
    result: list[Any] = []
    while index < len(tokens):
        current_indent, text = tokens[index]
        if current_indent < indent:
            break
        if current_indent > indent:
            raise YamlError(f"unexpected indentation at {text!r}")
        if not text.startswith("- "):
            break
        item_text = text[2:].strip()
        if ":" in item_text and not item_text.startswith("["):
            # list of maps: the first key sits on the dash line
            child_indent = current_indent + 2
            sub_tokens: list[tuple[int, str]] = [(child_indent, item_text)]
            index += 1
            while index < len(tokens) and tokens[index][0] > current_indent:
                sub_tokens.append(tokens[index])
                index += 1
            value, _ = _parse_map(sub_tokens, 0, child_indent)
            result.append(value)
        else:
            result.append(_parse_scalar(item_text))
            index += 1
    return result, index


def _mini_load(text: str) -> Any:
    tokens = _tokenize(text)
    if not tokens:
        return None
    value, index = _parse_block(tokens, 0, tokens[0][0])
    if index != len(tokens):
        raise YamlError(f"could not parse configuration near: {tokens[index][1]!r}")
    return value
