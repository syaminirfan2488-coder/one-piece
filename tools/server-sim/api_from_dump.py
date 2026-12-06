#!/usr/bin/env python3
"""Converts Roblox's API-Dump.json into a Luau table for the server sim's
strict member checks: classes -> superclass + members, and enums -> items.
Usage: api_from_dump.py API-Dump.json out.luau"""
import json, sys

def q(text):
    return json.dumps(text)


dump = json.load(open(sys.argv[1]))
out = ["return {", "classes = {"]
for cls in dump["Classes"]:
    members = []
    for m in cls.get("Members", []):
        kind = m["MemberType"]
        tags = m.get("Tags", []) or []
        sec = m.get("Security")
        if isinstance(sec, dict):
            read, write = sec.get("Read", "None"), sec.get("Write", "None")
        else:
            read = write = sec or "None"
        ok_read = read in ("None", "PluginSecurity") or kind != "Property"
        ok_write = write in ("None", "PluginSecurity")
        if kind == "Property":
            vt = m["ValueType"]
            readonly = "ReadOnly" in tags or not ok_write or "NotScriptable" in tags
            members.append('[%s]={k="P",c=%s,t=%s,ro=%s,nr=%s}' % (
                q(m["Name"]), q(vt["Category"]), q(vt["Name"]), "true" if readonly else "false",
                "true" if (not ok_read or "NotScriptable" in tags) else "false"))
        elif kind == "Function":
            members.append('[%s]={k="F"}' % q(m["Name"]))
        elif kind == "Event":
            members.append('[%s]={k="E"}' % q(m["Name"]))
        elif kind == "Callback":
            members.append('[%s]={k="C"}' % q(m["Name"]))
    out.append('[%s]={s=%s,m={%s}},' % (
        q(cls["Name"]), q(cls["Superclass"]) if cls["Superclass"] != "<<<ROOT>>>" else "nil",
        ",".join(members)))
out.append("},")
out.append("enums = {")
for enum in dump["Enums"]:
    items = ",".join('[%s]=%d' % (q(i["Name"]), i["Value"]) for i in enum["Items"])
    out.append('[%s]={%s},' % (q(enum["Name"]), items))
out.append("},")
# Legacy item names (e.g. KeyCode.Unknown -> KeyCode.None) still work in scripts.
out.append("legacy = {")
for enum in dump["Enums"]:
    pairs = []
    for i in enum["Items"]:
        for legacy in i.get("LegacyNames", []) or []:
            pairs.append('[%s]=%s' % (q(legacy), q(i["Name"])))
    if pairs:
        out.append('[%s]={%s},' % (q(enum["Name"]), ",".join(pairs)))
out.append("},")
out.append("}")
open(sys.argv[2], "w").write("\n".join(out))
