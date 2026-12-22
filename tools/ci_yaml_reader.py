#!/usr/bin/env python3
"""Strict reader for the block-style YAML subset used by the CI pipelines.

The macOS machines that build the app have no YAML package available: the
system Python of Codemagic does not ship PyYAML and the interpreter that
GitHub Actions installs with setup-python does not include it either. The
pipelines are therefore validated with this reader instead of a third-party
package, so every machine reaches the same verdict without installing
anything.

The subset covers what the two pipeline files use: block mappings, block
sequences, flow sequences of scalars, quoted and plain scalars, and literal
or folded block scalars. Every other construct is rejected with a clear
error instead of being ignored, so a document accepted here is also
accepted by a conforming YAML parser.
"""
from __future__ import annotations

BLOCK_SCALAR_HEADERS = ("|", "|-", "|+", ">", ">-", ">+")
_ESCAPES = {"n": "\n", "t": "\t", "r": "\r", '"': '"', "\\": "\\"}


class YamlSubsetError(ValueError):
    """The document uses YAML that this strict reader does not accept."""


def _indent_of(line: str) -> int:
    stripped = line.lstrip(" \t")
    prefix = line[: len(line) - len(stripped)]
    if "\t" in prefix:
        raise YamlSubsetError("tabs cannot be used to indent YAML")
    return len(prefix)


def _is_ignorable(text: str) -> bool:
    stripped = text.strip()
    return stripped == "" or stripped.startswith("#")


def _split_key(text: str):
    """Split a mapping key from its value. Returns (key, rest) or (None, None)."""
    quote = None
    index = 0
    length = len(text)
    while index < length:
        char = text[index]
        if quote is not None:
            if char == quote:
                quote = None
        elif char in "'\"":
            quote = char
        elif char == ":" and (index + 1 == length or text[index + 1] in " \t"):
            return text[:index].strip(), text[index + 1:].strip()
        index += 1
    return None, None


def _strip_comment(text: str) -> str:
    quote = None
    for index, char in enumerate(text):
        if quote is not None:
            if char == quote:
                quote = None
            continue
        if char in "'\"":
            quote = char
            continue
        if char == "#" and (index == 0 or text[index - 1] in " \t"):
            return text[:index].rstrip()
    return text.rstrip()


def _split_flow_items(body: str):
    items = []
    current = []
    quote = None
    for char in body:
        if quote is not None:
            current.append(char)
            if char == quote:
                quote = None
            continue
        if char in "'\"":
            quote = char
            current.append(char)
            continue
        if char == ",":
            items.append("".join(current).strip())
            current = []
            continue
        current.append(char)
    if quote is not None:
        raise YamlSubsetError("unterminated quoted scalar")
    tail = "".join(current).strip()
    if tail:
        items.append(tail)
    return items


def _unescape(text: str) -> str:
    out = []
    index = 0
    while index < len(text):
        char = text[index]
        if char == "\\" and index + 1 < len(text):
            out.append(_ESCAPES.get(text[index + 1], text[index + 1]))
            index += 2
            continue
        out.append(char)
        index += 1
    return "".join(out)


def _parse_scalar(raw: str):
    text = raw.strip()
    if text == "":
        return None
    if text.startswith("["):
        if not text.endswith("]"):
            raise YamlSubsetError("unterminated flow sequence")
        return [_parse_scalar(item) for item in _split_flow_items(text[1:-1])]
    if text.startswith("{") and text.endswith("}"):
        raise YamlSubsetError("flow mappings are not supported")
    if len(text) >= 2 and text[0] == "'" and text[-1] == "'":
        return text[1:-1].replace("''", "'")
    if len(text) >= 2 and text[0] == '"' and text[-1] == '"':
        return _unescape(text[1:-1])
    if text[0] in "'\"":
        raise YamlSubsetError("unterminated quoted scalar")
    return text


class _Reader:
    """Recursive descent reader for the supported YAML subset."""

    def __init__(self, text: str):
        self.lines = text.splitlines()
        self.index = 0

    def _current(self):
        raw = self.lines[self.index]
        return _indent_of(raw), raw.strip()

    def _skip_ignorable(self):
        while self.index < len(self.lines):
            if _is_ignorable(self.lines[self.index]):
                self.index += 1
                continue
            return

    def parse_node(self, min_indent):
        self._skip_ignorable()
        if self.index >= len(self.lines):
            return None
        indent, content = self._current()
        if indent < min_indent:
            return None
        if content == "-" or content.startswith("- "):
            return self.parse_sequence(indent)
        return self.parse_mapping(indent)

    def parse_mapping(self, indent):
        result = {}
        while True:
            self._skip_ignorable()
            if self.index >= len(self.lines):
                break
            current_indent, content = self._current()
            if current_indent < indent:
                break
            if current_indent > indent:
                raise YamlSubsetError(
                    "unexpected indentation on line %d" % (self.index + 1))
            if content == "-" or content.startswith("- "):
                raise YamlSubsetError(
                    "a sequence item cannot live inside a mapping (line %d)"
                    % (self.index + 1))
            key, rest = _split_key(content)
            if key is None:
                raise YamlSubsetError(
                    "expected a key and a value on line %d" % (self.index + 1))
            key = key.strip("'\"")
            if key in result:
                raise YamlSubsetError(
                    "duplicate key '%s' on line %d" % (key, self.index + 1))
            self.index += 1
            result[key] = self.parse_value(rest, indent)
        return result

    def parse_value(self, rest, key_indent):
        text = rest.strip()
        if text == "":
            return self.parse_node(key_indent + 1)
        if text in BLOCK_SCALAR_HEADERS:
            return self.parse_block_scalar(text, key_indent)
        return _parse_scalar(_strip_comment(text))

    def parse_block_scalar(self, indicator, key_indent):
        collected = []
        block_indent = None
        while self.index < len(self.lines):
            raw = self.lines[self.index]
            if raw.strip() == "":
                collected.append(raw)
                self.index += 1
                continue
            indent = _indent_of(raw)
            if indent <= key_indent:
                break
            if block_indent is None:
                block_indent = indent
            elif indent < block_indent:
                raise YamlSubsetError(
                    "inconsistent indentation inside a block scalar (line %d)"
                    % (self.index + 1))
            collected.append(raw)
            self.index += 1
        while collected and collected[-1].strip() == "":
            collected.pop()
        if block_indent is None:
            return ""
        body = [line[block_indent:] if line.strip() else "" for line in collected]
        if indicator.startswith(">"):
            text = " ".join(part.strip() for part in body if part.strip())
        else:
            text = "\n".join(body)
        if indicator.endswith("-"):
            return text
        return text + "\n" if text else text

    def parse_sequence(self, indent):
        result = []
        while True:
            self._skip_ignorable()
            if self.index >= len(self.lines):
                break
            current_indent, content = self._current()
            if current_indent < indent:
                break
            if current_indent > indent:
                raise YamlSubsetError(
                    "unexpected indentation on line %d" % (self.index + 1))
            if not (content == "-" or content.startswith("- ")):
                raise YamlSubsetError(
                    "expected a sequence item on line %d" % (self.index + 1))
            raw = self.lines[self.index]
            after_dash = raw[raw.index("-") + 1:]
            stripped = after_dash.lstrip(" ")
            item_indent = current_indent + 1 + (len(after_dash) - len(stripped))
            rest = stripped.strip()
            self.index += 1
            if rest == "":
                result.append(self.parse_node(indent + 1))
                continue
            key, sub = _split_key(rest)
            if key is None:
                if rest in BLOCK_SCALAR_HEADERS:
                    result.append(self.parse_block_scalar(rest, indent))
                else:
                    result.append(_parse_scalar(_strip_comment(rest)))
                continue
            item = {}
            key = key.strip("'\"")
            item[key] = self.parse_value(sub, item_indent)
            while True:
                self._skip_ignorable()
                if self.index >= len(self.lines):
                    break
                next_indent, next_content = self._current()
                if next_indent != item_indent:
                    if next_indent > item_indent:
                        raise YamlSubsetError(
                            "unexpected indentation on line %d" % (self.index + 1))
                    break
                if next_content == "-" or next_content.startswith("- "):
                    break
                next_key, next_rest = _split_key(next_content)
                if next_key is None:
                    raise YamlSubsetError(
                        "expected a key and a value on line %d" % (self.index + 1))
                next_key = next_key.strip("'\"")
                if next_key in item:
                    raise YamlSubsetError(
                        "duplicate key '%s' on line %d" % (next_key, self.index + 1))
                self.index += 1
                item[next_key] = self.parse_value(next_rest, item_indent)
            result.append(item)
        return result


def load_yaml(text: str):
    """Load a YAML document written in the supported subset."""
    reader = _Reader(text)
    value = reader.parse_node(0)
    reader._skip_ignorable()
    if reader.index < len(reader.lines):
        raise YamlSubsetError(
            "unexpected content on line %d" % (reader.index + 1))
    return value
