#!/usr/bin/env python3
"""Read-only check that a client is ready to launch.

Usage:
  scripts/doctor.py <client>
  scripts/doctor.py <client> --offline

Reports the token, ad account, page, pixel, Instagram id, both budget ceilings,
and whether the installed meta-ads package is 1.3.1. It creates nothing and
changes nothing.
"""

from __future__ import annotations

import importlib.machinery
import importlib.util
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# docs/getting-started.md and CI install this package version.
EXPECTED_VERSION = "1.3.1"
CLIENT_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_-]*$")


def load_check():
    path = str(ROOT / "bin" / "check")
    loader = importlib.machinery.SourceFileLoader("harness_check", path)
    spec = importlib.util.spec_from_loader("harness_check", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


def usage() -> int:
    print("usage: scripts/doctor.sh <client> [--offline]", file=sys.stderr)
    return 2


def metadata_version(path: Path) -> str | None:
    name = version = None
    try:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return None
    for line in lines:
        if line.startswith("Name: "):
            name = line.split(":", 1)[1].strip().lower()
        elif line.startswith("Version: ") and version is None:
            version = line.split(":", 1)[1].strip()
    if name in {"meta-ads", "meta_ads"} and version:
        return version
    return None


def lock_version(text: str) -> str | None:
    lines = text.splitlines()
    for index, line in enumerate(lines):
        if line.strip() != 'name = "meta-ads"':
            continue
        for follow in lines[index + 1:index + 6]:
            stripped = follow.strip()
            if stripped.startswith("version = "):
                return stripped.split("=", 1)[1].strip().strip('"')
            if stripped.startswith("name = ") or stripped.startswith("["):
                break
    return None


def installed_version(project: Path) -> str | None:
    if not project.is_dir():
        return None
    roots = [project / ".venv"] if (project / ".venv").is_dir() else []
    roots.append(project)
    seen = set()
    for root in roots:
        for meta in sorted(root.glob("**/*.dist-info/METADATA")):
            if meta in seen:
                continue
            seen.add(meta)
            found = metadata_version(meta)
            if found:
                return found
    lock = project / "uv.lock"
    if lock.is_file():
        try:
            return lock_version(lock.read_text(encoding="utf-8", errors="replace"))
        except OSError:
            return None
    return None


def project_dir(env: dict) -> Path:
    raw = (env.get("META_ADS_CLI_PROJECT") or "").strip() or "~/meta-ads-cli"
    return Path(raw).expanduser()


def ceiling_line(check, env: dict, key: str, label: str) -> tuple[str, bool]:
    raw = (env.get(key) or "").strip()
    if not re.fullmatch(r"[0-9]+", raw) or int(raw) <= 0:
        return f"{key} is not set. Add a whole number of cents to the client .env before any budget command.", False
    return f"{label} ceiling is ${check.dollars(int(raw))}.", True


def first_line(text: str) -> str:
    cleaned = " ".join((text or "").split())
    return cleaned[:300]


def run_meta(client: str, args: list[str]) -> subprocess.CompletedProcess:
    return subprocess.run(
        [str(ROOT / "bin" / "meta"), client, *args],
        capture_output=True,
        text=True,
    )


def main(argv: list[str]) -> int:
    if not argv or argv[0] in {"-h", "--help"}:
        return usage()
    offline = False
    if "--offline" in argv:
        offline = True
        argv = [arg for arg in argv if arg != "--offline"]
    if len(argv) != 1:
        return usage()
    client = argv[0]
    if not CLIENT_RE.fullmatch(client):
        print("Client name is not valid. Use letters, numbers, - and _.", file=sys.stderr)
        return 2
    env_path = ROOT / "clients" / client / ".env"
    if not env_path.is_file():
        print(f"No configuration for {client}. Expected clients/{client}/.env.")
        return 1

    check = load_check()
    env = check.load_env(env_path)
    problems = 0
    lines: list[str] = []

    token = (env.get("META_ADS_ACCESS_TOKEN") or "").strip()
    if not token:
        lines.append(f"META_ADS_ACCESS_TOKEN is empty. Put the system user token in clients/{client}/.env.")
        problems += 1
    elif token.startswith("op://"):
        lines.append("Token is a 1Password reference. A live check resolves it.")
    else:
        lines.append("Token is set.")

    account = (env.get("META_ADS_ACCOUNT_ID") or "").strip()
    if check.real_account(account):
        lines.append(f"Ad account is {account}.")
    else:
        lines.append("Ad account id is missing or still a placeholder. Set META_ADS_ACCOUNT_ID to an act_ id.")
        problems += 1

    for key, label in (
        ("META_MAX_DAILY_BUDGET_CENTS", "Daily"),
        ("META_MAX_LIFETIME_BUDGET_CENTS", "Lifetime"),
    ):
        sentence, ok = ceiling_line(check, env, key, label)
        lines.append(sentence)
        if not ok:
            problems += 1

    project = project_dir(env)
    if not project.is_dir():
        lines.append(f"Meta Ads CLI project was not found at {project}. Install 1.3.1 or set META_ADS_CLI_PROJECT.")
        problems += 1
        version = None
    else:
        version = installed_version(project)
        if version == EXPECTED_VERSION:
            lines.append(f"meta-ads {version} is installed.")
        elif version:
            lines.append(f"Installed meta-ads is {version}. This repo is written for {EXPECTED_VERSION}.")
            problems += 1
        else:
            lines.append(f"Could not find a meta-ads version in {project}. Install {EXPECTED_VERSION}.")
            problems += 1

    page = (env.get("META_PAGE_ID") or "").strip()
    pixel = (env.get("META_PIXEL_ID") or "").strip()
    instagram = (env.get("META_INSTAGRAM_USER_ID") or "").strip()
    page_ready = check.page_is_set(page)
    pixel_ready = check.page_is_set(pixel)
    instagram_ready = bool(re.fullmatch(r"\d+", instagram))
    if page_ready:
        lines.append(f"Page id is {page}.")
    else:
        lines.append("Note: META_PAGE_ID is empty. Set it before creating creatives.")
    if pixel_ready:
        lines.append(f"Pixel id is {pixel}.")
    else:
        lines.append("Note: META_PIXEL_ID is empty. Offsite-conversion campaigns need a pixel.")
    if instagram_ready:
        lines.append(f"Instagram user id is {instagram}.")
    else:
        lines.append("Note: META_INSTAGRAM_USER_ID is empty. Grouped placement ads need an Instagram identity.")

    live_blocked = problems > 0 and (not token or not check.real_account(account) or not project.is_dir())
    if offline:
        lines.append("Live checks skipped.")
    elif live_blocked:
        lines.append("Live checks skipped because the token, ad account, or CLI project is not ready.")
    else:
        if shutil.which("uv") is None:
            lines.append("uv is not installed, so the token could not be checked.")
            problems += 1
        else:
            auth = run_meta(client, ["auth", "status"])
            if auth.returncode == 0:
                lines.append("Token works.")
            else:
                detail = first_line(auth.stderr or auth.stdout)
                extra = f" {detail}" if detail else ""
                lines.append(f"Token check failed (auth status exited {auth.returncode}).{extra}")
                problems += 1

            accounts = run_meta(client, ["-o", "json", "--no-input", "ads", "adaccount", "list"])
            if accounts.returncode == 0 and account in (accounts.stdout or ""):
                lines.append(f"Ad account {account} is visible to this token.")
            elif accounts.returncode != 0:
                detail = first_line(accounts.stderr or accounts.stdout)
                lines.append(f"Ad account list failed.{(' ' + detail) if detail else ''}")
                problems += 1
            else:
                lines.append(f"Ad account {account} is not in the accounts this token can see.")
                problems += 1

            if page_ready:
                pages = run_meta(client, ["-o", "json", "--no-input", "ads", "page", "list"])
                if pages.returncode == 0 and page in (pages.stdout or ""):
                    lines.append(f"Page {page} is visible to this token.")
                elif pages.returncode != 0:
                    detail = first_line(pages.stderr or pages.stdout)
                    lines.append(f"Page list failed, so the page could not be checked.{(' ' + detail) if detail else ''}")
                    problems += 1
                else:
                    lines.append(f"Page {page} is not in the pages this token can see. Assign the Page to the system user.")
                    problems += 1

            if pixel_ready:
                dataset = run_meta(client, ["-o", "json", "--no-input", "ads", "dataset", "get", pixel])
                if dataset.returncode == 0:
                    lines.append(f"Pixel {pixel} is readable.")
                    stats = subprocess.run(
                        [str(ROOT / "scripts" / "graph.sh"), client, "GET", f"{pixel}/stats", "aggregation=event"],
                        capture_output=True,
                        text=True,
                    )
                    blob = (stats.stdout or "") + (stats.stderr or "")
                    if stats.returncode == 0 and "Purchase" not in blob:
                        lines.append(
                            "Note: Pixel stats have not shown Purchase yet. A sales campaign can be created paused. Fire Purchase before you start it."
                        )
                    elif stats.returncode != 0:
                        lines.append("Note: Pixel event stats could not be read. Confirm Purchase in Events Manager before a sales launch.")
                else:
                    detail = first_line(dataset.stderr or dataset.stdout)
                    lines.append(f"Pixel {pixel} could not be read.{(' ' + detail) if detail else ''}")
                    problems += 1

    for line in lines:
        print(line)
    if problems:
        return 1
    print("Doctor passed.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
