#!/usr/bin/env python3
"""List the Azure AI models this subscription can deploy.

azure-config.sh lists the models the lab deploys. This says what could go in
that list: every chat model offered in the region, when each version retires,
and how much quota is free. It only reads; nothing is deployed.

Usage
    ./probe_azure.py                      # every chat model
    ./probe_azure.py gpt-5 deepseek       # only names matching a filter
    ./probe_azure.py --location eastus2
    ./probe_azure.py --sku DataZoneStandard
    ./probe_azure.py --check gpt-4.1:2025-04-14[:100]

--check tests one model:version, and optionally a capacity in thousands of
tokens a minute, and answers through the exit code. check_env.sh uses it.

A model that can be deployed can still be poor at driving an agent. Try it in
OpenClaw before making it the default.

Needs the az CLI, signed in. No Python packages.
"""

import datetime
import json
import re
import subprocess
import sys

# Azure won't deploy these without your organization's details.
GATED_FORMATS = ("Anthropic",)


# ==============================================================================
# az CLI plumbing
# ==============================================================================

def az(args, timeout=180):
    """Run an az command and return (ok, parsed_json_or_error_text)."""
    try:
        out = subprocess.run(["az"] + args + ["--output", "json"],
                             capture_output=True, text=True, timeout=timeout)
    except FileNotFoundError:
        sys.exit("ERROR: az CLI not found in PATH.")
    except subprocess.TimeoutExpired:
        return False, "timed out after %ds" % timeout
    if out.returncode != 0:
        # az prints "ERROR: (Code) ..." then "Message: ..."; the Message line
        # is the readable one when present.
        err = out.stderr.strip()
        m = re.search(r"Message: (.*)", err) or re.search(r"ERROR: (.*)", err)
        return False, m.group(1).strip() if m else \
            (err.splitlines() or ["az exited %d" % out.returncode])[-1]
    try:
        return True, json.loads(out.stdout or "null")
    except ValueError:
        return True, None


def az_json(args, timeout=180):
    """az() for reads: return the parsed JSON, or None on any failure."""
    ok, data = az(args, timeout)
    return data if ok else None


def subscription():
    """Return the active subscription name, exiting if az is not logged in."""
    acct = az_json(["account", "show"], timeout=30)
    if not acct:
        sys.exit("ERROR: az CLI is not logged in.\n"
                 "  Run ./check_env.sh (service principal login) or az login.")
    return acct.get("name", "?")


def norm(name):
    """Normalise a model name for matching against quota names.

    The catalog says "gpt-4.1" where the quota list says "gpt4.1". Dropping
    hyphens makes both sides agree without a hand-maintained mapping.
    """
    return name.lower().replace("-", "")


def parse_date(value):
    """ISO date string -> date, or None."""
    if not value:
        return None
    try:
        return datetime.date.fromisoformat(value[:10])
    except ValueError:
        return None


# ==============================================================================
# Catalog and quota
# ==============================================================================

def catalog(location, sku):
    """Every chat model offered in this location with this SKU.

    Returns:
        List of dicts: format, name, version, lifecycle, retires, default.
    """
    data = az_json(["cognitiveservices", "model", "list",
                    "--location", location])
    if data is None:
        sys.exit("ERROR: could not read the model catalog for %s." % location)

    rows = {}
    for entry in data:
        m = entry.get("model") or {}
        # Chat only: embedding, image, audio and speech models cannot answer
        # a chat-completions probe and cannot drive an agent.
        if (m.get("capabilities") or {}).get("chatCompletion") != "true":
            continue
        # Rerank models are flagged chatCompletion in the catalog but only
        # score documents; every chat call to one is a 404.
        if "rerank" in (m.get("name") or "").lower():
            continue
        skus = [s for s in (m.get("skus") or []) if s.get("name") == sku]
        if not skus:
            continue
        # A SKU can be listed more than once with different retirement dates;
        # the latest one is what a new deployment gets.
        sku_retire = max((parse_date(s.get("deprecationDate")) for s in skus
                          if s.get("deprecationDate")), default=None)
        inference_retire = parse_date((m.get("deprecation") or {})
                                      .get("inference"))
        retires = min((d for d in (sku_retire, inference_retire) if d),
                      default=None)
        key = (m.get("format"), m.get("name"), m.get("version"))
        rows[key] = {
            "format": m.get("format") or "?",
            "name": m.get("name"),
            "version": m.get("version"),
            "lifecycle": m.get("lifecycleStatus") or "?",
            "retires": retires,
            "default": bool(m.get("isDefaultVersion")),
        }
    return sorted(rows.values(),
                  key=lambda r: (r["format"].lower(), r["name"].lower(),
                                 r["version"]))


def quota(location, sku):
    """Map normalised model name -> (used, limit) for this SKU.

    OpenAI models are metered as "OpenAI.<sku>.<name>", everything else as
    "AIServices.<sku>.<name>"; both are read.
    """
    data = az_json(["cognitiveservices", "usage", "list",
                    "--location", location]) or []
    out = {}
    for u in data:
        name = (u.get("name") or {}).get("value") or ""
        parts = name.split(".", 2)
        if len(parts) == 3 and parts[1] == sku:
            out[norm(parts[2])] = (u.get("currentValue") or 0,
                                   u.get("limit") or 0)
    return out


def verdict(row, q, capacity=None):
    """Classify one catalog row as ok / warn / gated / fail, with a reason."""
    today = datetime.date.today()
    if row["lifecycle"].lower() in ("deprecated", "retired"):
        return "fail", "lifecycle is %s" % row["lifecycle"]
    if row["retires"] and row["retires"] <= today:
        return "fail", "retired %s" % row["retires"]
    used, limit = q.get(norm(row["name"]), (None, None))
    if limit is not None and limit <= 0:
        return "fail", "quota limit is 0 for this subscription"
    if row["format"] in GATED_FORMATS:
        return "gated", "needs org details to deploy"
    if limit is None:
        # A handful of catalog models have no quota line at all. Only a
        # deploy says whether they work.
        return "warn", "no quota entry"
    free = limit - used
    if capacity is not None and free < capacity:
        # Not a hard failure: on a redeploy our own deployment is part of
        # "used", so free quota legitimately looks short.
        return "warn", "only %d of %d free (want %d)" % (free, limit, capacity)
    if row["lifecycle"].lower() in ("legacy", "deprecating"):
        return "warn", "lifecycle is %s" % row["lifecycle"]
    if row["lifecycle"].lower() == "preview":
        # Many non-OpenAI models carry a 2099-12-31 placeholder date, so only
        # mention retirement when it is real and near.
        days = (row["retires"] - today).days if row["retires"] else None
        return "warn", "Preview" + (" -- retires in %d days" % days
                                    if days is not None and days < 365
                                    else "")
    if row["retires"] and (row["retires"] - today).days < 90:
        return "warn", "retires in %d days" % (row["retires"] - today).days
    return "ok", ""



# ==============================================================================
# Main
# ==============================================================================

def take_value(args, flag, cast, example):
    """Remove "flag value" from args and return value, or None if absent."""
    if flag not in args:
        return None
    i = args.index(flag)
    try:
        value = cast(args[i + 1])
    except (IndexError, ValueError):
        sys.exit("ERROR: %s needs a value, e.g. %s %s" % (flag, flag, example))
    del args[i:i + 2]
    return value


def main():
    args = sys.argv[1:]

    # Must match AZURE_LOCATION / AZURE_SKU in azure-config.sh. Availability
    # and quota are per region and per SKU, so checking any other pair proves
    # nothing about the deploy.
    location = take_value(args, "--location", str, "westus3") or "centralus"
    sku = take_value(args, "--sku", str, "DataZoneStandard") or \
        "GlobalStandard"

    check_mode = len(args) >= 2 and args[0] == "--check"
    filters = [] if check_mode else [a.lower() for a in args]

    sub = subscription()
    rows = catalog(location, sku)
    q = quota(location, sku)

    # --------------------------------------------------------------------------
    # --check model:version[:capacity]
    # --------------------------------------------------------------------------
    if check_mode:
        parts = args[1].split(":")
        if len(parts) < 2:
            sys.exit("ERROR: --check needs model:version, e.g. "
                     "gpt-4.1:2025-04-14")
        name, version = parts[0], parts[1]
        capacity = int(parts[2]) if len(parts) > 2 and parts[2] else None
        match = [r for r in rows if r["name"] == name
                 and r["version"] == version]
        if not match:
            versions = [r["version"] for r in rows if r["name"] == name]
            hint = (" -- offered versions: %s" % ", ".join(versions)
                    if versions else " -- no chat model by that name here")
            print("FAIL: %s:%s not in the %s catalog for %s%s"
                  % (name, version, sku, location, hint))
            return 1
        row = match[0]
        level, reason = verdict(row, q, capacity)
        if level in ("fail", "gated"):
            print("FAIL: %s:%s in %s -- %s" % (name, version, location, reason))
            return 1
        retires = row["retires"] or "no date"
        extra = (" (WARNING: %s)" % reason) if level == "warn" else ""
        print("OK: %s:%s (%s) deployable in %s as %s, retires %s%s"
              % (name, version, row["format"], location, sku, retires, extra))
        return 0

    # --------------------------------------------------------------------------
    # Catalog report
    # --------------------------------------------------------------------------
    print("subscription : %s" % sub)
    print("location     : %s" % location)
    print("sku          : %s" % sku)
    print("filters      : %s\n"
          % (filters or "(none -- every chat model in the catalog)"))

    if filters:
        rows = [r for r in rows
                if any(f in (r["name"] + " " + r["format"]).lower()
                       for f in filters)]
    if not rows:
        print("No chat models matched.")
        return 1

    print("Catalog (%d model versions, %d providers):\n"
          % (len(rows), len({r["format"] for r in rows})))
    print("  %-5s %-11s %-32s %-12s %-19s %-11s %s"
          % ("", "PROVIDER", "MODEL", "VERSION", "LIFECYCLE", "RETIRES",
             "QUOTA FREE"))
    flags = {"ok": "OK", "warn": "WARN", "gated": "GATED", "fail": "NO"}
    for r in rows:
        level, reason = verdict(r, q)
        used, limit = q.get(norm(r["name"]), (None, None))
        free = ("%d/%d" % (limit - used, limit)) if limit is not None else "-"
        print("  %-5s %-11s %-32s %-12s %-19s %-11s %s%s"
              % (flags[level], r["format"][:11], r["name"][:32],
                 r["version"][:12], r["lifecycle"], r["retires"] or "-",
                 free, ("  " + reason) if reason else ""))

    print()
    print("OK = deployable. WARN = deployable but Legacy, Preview, retiring")
    print("within 90 days, short on quota, or with no quota entry. GATED =")
    print("needs your organization details to deploy (Claude). NO = cannot")
    print("be deployed here.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
