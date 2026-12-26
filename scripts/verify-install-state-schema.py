#!/usr/bin/env python3
"""Fail when a lifecycle adapter drifts from its Install identity schema contract."""

import json
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SCHEMA = json.loads((ROOT / "scripts/lib/install-state-schema.json").read_text())
EXPECTED = SCHEMA["fields"]
FORMAT = SCHEMA["format"]
READABLE = SCHEMA["readable_formats"]


def require(condition: bool, message: str) -> None:
    if not condition:
        raise SystemExit(f"install-state schema drift: {message}")


def powershell_fields(text: str, name: str) -> None:
    match = re.search(r"\$StateFields = @\((.*?)\n\)", text, re.S)
    require(match is not None, f"{name} has no closed field set")
    actual = re.findall(r"'([A-Z_]+)'", match.group(1))
    require(actual == EXPECTED, f"{name} field order is {actual}")


def bash_fields(text: str, name: str) -> None:
    match = re.search(r'^STATE_KEYS="([A-Z_ ]+)"$', text, re.M)
    require(match is not None, f"{name} has no closed field set")
    require(match.group(1).split() == EXPECTED, f"{name} field order differs")
    load = text.split("load_state() {", 1)[1].split("\n}", 1)[0]
    whitelist = re.search(r'case "\$key" in\n\s*([A-Z_|]+)\)', load)
    require(whitelist is not None, f"{name} has no parser field whitelist")
    require(whitelist.group(1).split("|") == EXPECTED, f"{name} parser whitelist differs")


texts = {name: (ROOT / name).read_text() for name in (
    "install.sh", "uninstall.sh", "install.ps1", "uninstall.ps1"
)}
for name in ("install.sh", "uninstall.sh"):
    bash_fields(texts[name], name)
for name in ("install.ps1", "uninstall.ps1"):
    powershell_fields(texts[name], name)

bash_writer = texts["install.sh"].split("write_state() {", 1)[1].split("\n}", 1)[0]
require(re.findall(r"([A-Z_]+)=", bash_writer) == EXPECTED,
        "install.sh writer order differs")
ps_writer = texts["install.ps1"].split("$stateLines = @(", 1)[1].split("\n)", 1)[0]
require(re.findall(r'["\']([A-Z_]+)=', ps_writer) == EXPECTED,
        "install.ps1 writer order differs")

for name, text in texts.items():
    require("install-state" in text, f"{name} does not identify the state artifact")
    require(not re.search(r'^\s*(?:source|\.)\s+[^\n]*install-state', text, re.M),
            f"{name} executes Install identity data")

for name in ("install.sh", "uninstall.sh"):
    text = texts[name]
    require("*//*|*/../*|*/..|*/./*|*/." in text,
            f"{name} does not reject non-normalized paths")
    require("0:0:0|0:0:1|1:0:0|1:0:1|1:1:0|1:1:1" in text,
            f"{name} does not enforce EDGE requires BUILD")
for name in ("install.ps1", "uninstall.ps1"):
    text = texts[name]
    require("[IO.Path]::GetFullPath($Value)" in text and "$Value -ceq $full" in text,
            f"{name} does not enforce normalized paths")
    require("$pathTail -match '[\\\\/]{2,}'" in text,
            f"{name} does not reject repeated path separators consistently")
    require("$State.EDGE -eq '1' -and $State.BUILD -ne '1'" in text,
            f"{name} does not enforce EDGE requires BUILD")

NEW_IN_4 = {"EGRESS": "open"}
NEW_IN_3 = {"FORWARD_SSH_AGENT": "0", "MEMORY_LIMIT": "auto", "CPU_LIMIT": "auto", **NEW_IN_4}
require(READABLE["1"]["absent_fields"] == {"MOUNT_SSH": "0", **NEW_IN_3},
        "FORMAT=1 compatibility defaults changed")
require(READABLE["2"]["absent_fields"] == NEW_IN_3, "FORMAT=2 compatibility defaults changed")
require(READABLE["3"]["absent_fields"] == NEW_IN_4, "FORMAT=3 compatibility defaults changed")
require(READABLE[str(FORMAT)]["absent_fields"] == {}, f"FORMAT={FORMAT} must define every field")
require(f"printf 'FORMAT={FORMAT}\\n" in bash_writer, f"install.sh does not write FORMAT={FORMAT}")
require(f"'FORMAT={FORMAT}'" in ps_writer, f"install.ps1 does not write FORMAT={FORMAT}")
BASH_ABSENT = "MOUNT_SSH:1|FORWARD_SSH_AGENT:1|FORWARD_SSH_AGENT:2|MEMORY_LIMIT:1|MEMORY_LIMIT:2|CPU_LIMIT:1|CPU_LIMIT:2|EGRESS:1|EGRESS:2|EGRESS:3"
require(sorted(BASH_ABSENT.split("|")) == sorted(
    f"{field}:{fmt}" for fmt, spec in READABLE.items() for field in spec["absent_fields"]),
    "verifier's Bash absent-field table differs from the schema")
for name in ("install.sh", "uninstall.sh"):
    text = texts[name]
    require('case "$STATE_FORMAT" in 1|2|3|4) ;;' in text, f"{name} does not accept exactly FORMAT 1, 2, 3, and 4")
    require(BASH_ABSENT + ") return 0 ;;" in text and "is not part of FORMAT=$STATE_FORMAT" in text,
            f"{name} does not apply older-format field compatibility")
    for flag in ("MOUNT_SSH", "FORWARD_SSH_AGENT"):
        require(f"invalid {flag} flag" in text, f"{name} does not enforce the {flag} flag")
    require("valid_memory_limit() { [[ \"$1\" =~ ^(auto|0|[1-9][0-9]{0,8}[mg])$ ]]; }" in text,
            f"{name} does not enforce MEMORY_LIMIT")
    require("invalid CPU_LIMIT" in text, f"{name} does not enforce CPU_LIMIT")
    require("in open|audit|allowlist) ;; *) invalid_state" in text, f"{name} does not enforce EGRESS")
for name in ("install.ps1", "uninstall.ps1"):
    text = texts[name]
    require("$State.FORMAT -cnotin @('1', '2', '3', '4')" in text, f"{name} does not accept exactly FORMAT 1, 2, 3, and 4")
    require("$StateAbsentFields" in text and "is not part of FORMAT=" in text,
            f"{name} does not apply older-format field compatibility")
    for flag in ("MOUNT_SSH", "FORWARD_SSH_AGENT"):
        require(f"$State.{flag} -cnotin @('0', '1')" in text, f"{name} does not enforce the {flag} flag")
    require("'^(auto|0|[1-9][0-9]{0,8}[mg])$'" in text, f"{name} does not enforce MEMORY_LIMIT")
    require("'^(auto|0|[1-9][0-9]{0,3}(\\.[0-9]{1,2})?|0\\.[0-9]{1,2})$'" in text,
            f"{name} does not enforce CPU_LIMIT")
    require("$State.EGRESS -cnotin @('open', 'audit', 'allowlist')" in text, f"{name} does not enforce EGRESS")

print(f"ok - Install identity adapters match the authoritative FORMAT={FORMAT} schema")
