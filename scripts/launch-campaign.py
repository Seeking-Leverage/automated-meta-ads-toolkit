#!/usr/bin/env python3
"""Create a campaign, one ad set, and its creatives and ads, all PAUSED.

Usage:
  scripts/launch-campaign.py --dry-run <client> <slug>
  scripts/launch-campaign.py --confirm <client> <slug>

--confirm runs bin/check, then creates only the objects that do not already
have an id in state.json. It never sets ACTIVE and it never pauses.
"""

from __future__ import annotations

import datetime
import importlib.machinery
import importlib.util
import json
import mimetypes
import re
import shlex
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CLIENT_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_-]*$")
SLUG_RE = re.compile(r"^[a-z0-9][a-z0-9-]*$")
URL_TAGS = (
    "utm_source=facebook&utm_medium=paid&utm_campaign={{campaign.name}}"
    "&utm_term={{adset.name}}&utm_content={{ad.name}}"
)


def load_check():
    path = str(ROOT / "bin" / "check")
    loader = importlib.machinery.SourceFileLoader("harness_check", path)
    spec = importlib.util.spec_from_loader("harness_check", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


def now() -> str:
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def redact(text: str) -> str:
    return re.sub(r"EAA[A-Za-z0-9]+", "***REDACTED***", text or "")


def format_cmd(argv: list[str]) -> str:
    shown = []
    for arg in argv:
        if arg.startswith("EAA") or "access_token=" in arg:
            shown.append("***REDACTED***")
        else:
            shown.append(arg)
    return redact(" ".join(shlex.quote(part) for part in shown))


def usage() -> int:
    print(
        "usage: scripts/launch-campaign.sh --dry-run|--confirm <client> <slug>",
        file=sys.stderr,
    )
    return 2


def campaign_dir_for(client: str, slug: str) -> Path:
    return ROOT / "clients" / client / "campaigns" / slug


def load_state(path: Path) -> dict:
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        print(f"state.json could not be read: {exc}")
        raise SystemExit(1)
    if not isinstance(data, dict):
        print("state.json is not an object. Move it aside, then run the launch again.")
        raise SystemExit(1)
    return data


def save_state(path: Path, state: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")
    tmp.replace(path)


def log_event(path: Path, event: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    row = {"ts": now(), **event}
    with path.open("a", encoding="utf-8") as handle:
        handle.write(json.dumps(row, ensure_ascii=False) + "\n")


def object_id(node) -> str:
    if isinstance(node, dict):
        return str(node.get("id") or "").strip()
    return ""


def find_named(items, name: str) -> dict | None:
    if not isinstance(items, list):
        return None
    for item in items:
        if isinstance(item, dict) and item.get("name") == name:
            return item
    return None


def account_id(check, spec: dict, env: dict) -> str:
    account = check.as_text(spec.get("ad_account_id"))
    if not check.real_account(account):
        account = check.as_text(env.get("META_ADS_ACCOUNT_ID"))
    return account


def budget_flags(campaign: dict) -> tuple[list[str], str | None]:
    daily = campaign.get("daily_budget_cents")
    lifetime = campaign.get("lifetime_budget_cents")
    has_daily = isinstance(daily, int)
    has_life = isinstance(lifetime, int)
    if has_daily and has_life:
        return [], "Set daily_budget_cents or lifetime_budget_cents, not both."
    if has_daily:
        return ["--daily-budget", str(daily)], None
    if has_life:
        return ["--lifetime-budget", str(lifetime)], None
    return [], "Set daily_budget_cents or lifetime_budget_cents. The number is cents, so 5000 means $50."


def meta_argv(client: str, account: str, args: list[str]) -> list[str]:
    return [
        str(ROOT / "bin" / "meta"),
        client,
        "-o", "json",
        "--no-input",
        "ads",
        "--ad-account-id", account,
        *args,
    ]


def graph_version() -> str:
    path = ROOT / "bin" / "lib" / "graph-version.sh"
    for line in path.read_text(encoding="utf-8").splitlines():
        if "META_GRAPH_VERSION:=" in line:
            return line.split(":=", 1)[1].rstrip("}").strip()
    return "v26.0"


def load_hashes(campaign_dir: Path) -> dict[str, str]:
    path = campaign_dir / "image-hashes.json"
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    if not isinstance(data, dict):
        return {}
    return {str(key): str(value) for key, value in data.items() if str(value).strip()}


def save_hashes(campaign_dir: Path, hashes: dict[str, str]) -> None:
    path = campaign_dir / "image-hashes.json"
    path.write_text(json.dumps(hashes, indent=2) + "\n", encoding="utf-8")


def upload_image(account: str, token: str, path: Path) -> str:
    boundary = "----HarnessImageUpload"
    filename = path.name
    content_type = mimetypes.guess_type(filename)[0] or "application/octet-stream"
    body = b"".join([
        f"--{boundary}\r\n".encode(),
        f'Content-Disposition: form-data; name="filename"; filename="{filename}"\r\n'.encode(),
        f"Content-Type: {content_type}\r\n\r\n".encode(),
        path.read_bytes(),
        f"\r\n--{boundary}--\r\n".encode(),
    ])
    request = urllib.request.Request(
        f"https://graph.facebook.com/{graph_version()}/{account}/adimages",
        data=body,
        method="POST",
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": f"multipart/form-data; boundary={boundary}",
        },
    )
    try:
        with urllib.request.urlopen(request) as response:
            payload = json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", errors="replace")
        raise RuntimeError(redact(detail) or f"image upload failed ({exc.code})") from exc
    images = payload.get("images") if isinstance(payload, dict) else None
    if not isinstance(images, dict) or not images:
        raise RuntimeError("image upload returned no hash")
    first = next(iter(images.values()))
    image_hash = first.get("hash") if isinstance(first, dict) else ""
    if not image_hash:
        raise RuntimeError("image upload returned no hash")
    return str(image_hash)


def placement_feed(check, creative: dict, hashes: dict[str, str], campaign_dir: Path) -> dict:
    name = check.as_text(creative.get("name"))
    placed = check.placement_map(creative) or {}
    images = []
    for slot, suffix in (("feed", "feed"), ("story", "story"), ("square", "square")):
        rel = check.as_text(placed.get(slot))
        filename = Path(rel).name
        images.append({
            "hash": hashes[filename],
            "adlabels": [{"name": f"{name}_{suffix}"}],
        })
    feed = {
        "images": images,
        "bodies": [{"text": check.as_text(creative.get("body"))}],
        "titles": [{"text": check.as_text(creative.get("title"))}],
        "link_urls": [{"website_url": check.as_text(creative.get("link_url"))}],
        "call_to_action_types": [check.as_text(creative.get("cta"))],
        "ad_formats": ["SINGLE_IMAGE"],
        "optimization_type": "PLACEMENT",
        "asset_customization_rules": [
            {
                "customization_spec": {
                    "publisher_platforms": ["facebook", "instagram"],
                    "facebook_positions": ["feed", "marketplace"],
                    "instagram_positions": ["stream", "explore", "profile_feed"],
                },
                "image_label": {"name": f"{name}_feed"},
            },
            {
                "customization_spec": {
                    "publisher_platforms": ["facebook", "instagram"],
                    "facebook_positions": ["story"],
                    "instagram_positions": ["story"],
                },
                "image_label": {"name": f"{name}_story"},
            },
            {
                "customization_spec": {},
                "image_label": {"name": f"{name}_square"},
            },
        ],
    }
    description = check.as_text(creative.get("description"))
    if description:
        feed["descriptions"] = [{"text": description}]
    return feed


def ensure_placement_assets(
    check,
    creatives: list,
    campaign_dir: Path,
    env: dict,
    account: str,
    log_path: Path | None,
    upload: bool = True,
) -> str | None:
    grouped = [item for item in creatives if isinstance(item, dict) and check.placement_map(item)]
    if not grouped:
        return None
    hashes = load_hashes(campaign_dir)
    token = check.as_text(env.get("META_ADS_ACCESS_TOKEN"))
    feeds_dir = campaign_dir / "feeds"
    feeds_dir.mkdir(parents=True, exist_ok=True)
    for creative in grouped:
        placed = check.placement_map(creative) or {}
        for slot in ("square", "feed", "story"):
            rel = check.as_text(placed.get(slot))
            media = Path(rel) if Path(rel).is_absolute() else (campaign_dir / rel).resolve()
            filename = media.name
            if hashes.get(filename):
                continue
            if not upload:
                hashes[filename] = f"pending-{filename}"
                continue
            if not token:
                return "META_ADS_ACCESS_TOKEN is empty, so placement images could not be uploaded."
            try:
                hashes[filename] = upload_image(account, token, media)
            except (OSError, RuntimeError, ValueError) as exc:
                return f"Could not upload {filename}: {exc}"
            if log_path is not None:
                log_event(log_path, {
                    "kind": "out_of_band_patch",
                    "target": "creative",
                    "id": account,
                    "method": "graph_api",
                    "result": f"uploaded {filename}",
                    "note": "Placement grouping needs image hashes. Token stayed off argv.",
                })
        if upload:
            save_hashes(campaign_dir, hashes)
        name = check.as_text(creative.get("name"))
        feed_path = feeds_dir / f"{name}.json"
        feed_path.write_text(json.dumps(placement_feed(check, creative, hashes, campaign_dir), indent=2) + "\n", encoding="utf-8")
    return None


def creative_argv(check, creative: dict, campaign_dir: Path, env: dict) -> list[str]:
    name = check.as_text(creative.get("name"))
    story = check.post_story_id(creative)
    if story:
        return [
            "creative", "create",
            "--name", name,
            "--object-story-id", story,
            "--url-tags", URL_TAGS,
            "--status", "PAUSED",
        ]
    page = check.as_text(creative.get("page_id"))
    if not check.page_is_set(page):
        page = check.as_text(env.get("META_PAGE_ID"))
    placed = check.placement_map(creative)
    if placed:
        feed_path = (campaign_dir / "feeds" / f"{name}.json").resolve()
        argv = [
            "creative", "create",
            "--name", name,
            "--page-id", page,
            "--asset-feed-spec", f"@{feed_path}",
            "--url-tags", URL_TAGS,
            "--status", "PAUSED",
        ]
        instagram = check.instagram_user_id(creative, env)
        if instagram:
            argv[6:6] = ["--instagram-user-id", instagram]
        return argv
    image = check.as_text(creative.get("image"))
    video = check.as_text(creative.get("video"))
    rel = image or video
    media = Path(rel) if Path(rel).is_absolute() else (campaign_dir / rel).resolve()
    argv = [
        "creative", "create",
        "--name", name,
        "--page-id", page,
        "--image" if image else "--video", str(media),
        "--link-url", check.as_text(creative.get("link_url")),
        "--url-tags", URL_TAGS,
        "--call-to-action", check.as_text(creative.get("cta")),
        "--status", "PAUSED",
    ]
    body = check.as_text(creative.get("body"))
    title = check.as_text(creative.get("title"))
    description = check.as_text(creative.get("description"))
    if body:
        argv[6:6] = ["--body", body]
    if title:
        # Keep title next to the link. Insert before --link-url.
        link_at = argv.index("--link-url")
        argv[link_at:link_at] = ["--title", title]
    if description:
        link_at = argv.index("--link-url")
        argv[link_at:link_at] = ["--description", description]
    return argv


def copy_gaps(check, creatives: list) -> list[str]:
    gaps = []
    for creative in creatives:
        if not isinstance(creative, dict):
            gaps.append("A creative entry is empty.")
            continue
        name = check.as_text(creative.get("name")) or "(unnamed)"
        if check.post_story_id(creative):
            continue
        if not check.as_text(creative.get("body")):
            gaps.append(f"Creative '{name}' has no body text. The launch will not send an empty ad.")
        if not check.as_text(creative.get("title")):
            gaps.append(f"Creative '{name}' has no title.")
        if not check.as_text(creative.get("link_url")):
            gaps.append(f"Creative '{name}' has no link_url.")
    return gaps


def build_plan(check, spec: dict, campaign_dir: Path, env: dict, account: str):
    campaign = spec.get("campaign") if isinstance(spec.get("campaign"), dict) else {}
    adset = spec.get("adset") if isinstance(spec.get("adset"), dict) else {}
    creatives = spec.get("creatives") if isinstance(spec.get("creatives"), list) else []
    ads = spec.get("ads") if isinstance(spec.get("ads"), list) else []
    money, money_problem = budget_flags(campaign)
    countries = adset.get("countries") if isinstance(adset.get("countries"), list) else []
    codes = ",".join(check.as_text(code) for code in countries)
    campaign_args = [
        "campaign", "create",
        "--name", check.as_text(campaign.get("name")),
        "--objective", check.as_text(campaign.get("objective")),
        *money,
        "--special-ad-categories", ",".join(check.category_list(campaign)),
        "--status", "PAUSED",
    ]
    adset_args = [
        "adset", "create",
        "--campaign-id", "<campaign id>",
        "--name", check.as_text(adset.get("name")),
        "--optimization-goal", check.as_text(adset.get("optimization_goal")),
        "--billing-event", check.as_text(adset.get("billing_event")),
    ]
    targeting = check.targeting_spec(adset)
    if targeting is not None:
        adset_args.extend(["--targeting", json.dumps(targeting, separators=(",", ":"))])
    else:
        adset_args.extend(["--targeting-countries", codes])
    adset_args.extend(["--status", "PAUSED"])
    goal = check.as_text(adset.get("optimization_goal"))
    promoted = check.promoted_object_payload(adset)
    if promoted is not None:
        adset_args.extend(["--promoted-object", json.dumps(promoted, separators=(",", ":"))])
    elif goal == "OFFSITE_CONVERSIONS":
        pixel = check.as_text(adset.get("pixel_id")) or check.as_text(env.get("META_PIXEL_ID"))
        event = check.as_text(adset.get("custom_event_type"))
        if pixel:
            status_at = adset_args.index("--status")
            adset_args[status_at:status_at] = ["--pixel-id", pixel]
        if event:
            adset_args.extend(["--custom-event-type", event])
    beneficiary = check.as_text(adset.get("dsa_beneficiary"))
    payor = check.as_text(adset.get("dsa_payor"))
    if beneficiary:
        adset_args.extend(["--dsa-beneficiary", beneficiary])
    if payor:
        adset_args.extend(["--dsa-payor", payor])
    creative_cmds = []
    for creative in creatives:
        if isinstance(creative, dict):
            creative_cmds.append(creative_argv(check, creative, campaign_dir, env))
    ad_cmds = []
    by_creative = {}
    for ad in ads:
        if not isinstance(ad, dict):
            continue
        ref = check.as_text(ad.get("creative_ref"))
        by_creative[ref] = ad
        ad_args = [
            "ad", "create",
            "--adset-id", "<ad set id>",
            "--name", check.as_text(ad.get("name")),
            "--creative-id", f"<creative id for {ref}>",
            "--status", "PAUSED",
        ]
        domain = check.as_text(ad.get("conversion_domain"))
        if domain:
            ad_args[-2:-2] = ["--conversion-domain", domain]
        ad_cmds.append((ref, ad_args))
    return {
        "campaign": campaign,
        "adset": adset,
        "creatives": creatives,
        "ads": ads,
        "by_creative": by_creative,
        "money_problem": money_problem,
        "campaign_args": campaign_args,
        "adset_args": adset_args,
        "creative_cmds": creative_cmds,
        "ad_cmds": ad_cmds,
        "account": account,
    }


def print_plan(client: str, plan: dict) -> None:
    account = plan["account"]
    print("Dry run. Nothing will be created.")
    for args in (plan["campaign_args"], plan["adset_args"], *plan["creative_cmds"]):
        print(format_cmd(meta_argv(client, account, args)))
    for _ref, args in plan["ad_cmds"]:
        print(format_cmd(meta_argv(client, account, args)))


def run_create(client: str, account: str, step: str, args: list[str], log_path: Path) -> str | None:
    argv = meta_argv(client, account, args)
    log_event(log_path, {
        "kind": "step_attempt",
        "step": step,
        "attempt": 1,
        "cmd": format_cmd(argv),
    })
    started = time.monotonic()
    proc = subprocess.run(argv, capture_output=True, text=True)
    if proc.returncode != 0:
        detail = " ".join((proc.stderr or proc.stdout or "the CLI returned an error").split())
        log_event(log_path, {
            "kind": "step_fail",
            "step": step,
            "attempt": 1,
            "error": redact(detail),
            "duration_sec": round(time.monotonic() - started, 3),
        })
        print(redact(detail))
        return None
    ident = subprocess.run(
        [str(ROOT / "bin" / "meta-id")],
        input=proc.stdout,
        capture_output=True,
        text=True,
    )
    object_id_text = ident.stdout.strip()
    if ident.returncode != 0 or not object_id_text:
        log_event(log_path, {
            "kind": "step_fail",
            "step": step,
            "attempt": 1,
            "error": "bin/meta-id could not read an id from the CLI output.",
            "duration_sec": round(time.monotonic() - started, 3),
        })
        print("bin/meta-id could not read an id. Nothing was saved for this step.")
        if proc.stdout.strip():
            print(redact(proc.stdout.strip()))
        return None
    log_event(log_path, {
        "kind": "step_success",
        "step": step,
        "attempt": 1,
        "id": object_id_text,
        "duration_sec": round(time.monotonic() - started, 3),
    })
    return object_id_text


def remember(items: list, record: dict) -> None:
    current = find_named(items, record["name"])
    if current is None:
        items.append(record)
        return
    current.clear()
    current.update(record)


def ads_manager_link(account: str, campaign_id: str) -> str:
    act = account[4:] if account.startswith("act_") else account
    return (
        "https://business.facebook.com/adsmanager/manage/campaigns"
        f"?act={act}&selected_campaign_ids={campaign_id}"
    )


def finish(log_path: Path, started: float, steps_total: int, steps_succeeded: int, final_state: str) -> None:
    log_event(log_path, {
        "kind": "launch_complete",
        "duration_sec": round(time.monotonic() - started, 3),
        "steps_total": steps_total,
        "steps_succeeded": steps_succeeded,
        "retries_total": 0,
        "out_of_band_patches": 0,
        "final_state": final_state,
    })


def launch(client: str, slug: str, plan: dict, state: dict) -> int:
    campaign_dir = campaign_dir_for(client, slug)
    state_path = campaign_dir / "state.json"
    log_path = campaign_dir / "launch.log"
    account = plan["account"]
    check = plan["check"]
    campaign = plan["campaign"]
    adset = plan["adset"]
    creatives = [item for item in plan["creatives"] if isinstance(item, dict)]
    steps_total = 2 + len(creatives) + len(plan["ad_cmds"])
    if not state:
        state = {
            "spec_path": f"clients/{client}/campaigns/{slug}/campaign.yaml",
            "ad_account_id": account,
            "started_at": now(),
            "campaign": {},
            "adset": {},
            "creatives": [],
            "ads": [],
        }
    state["spec_path"] = f"clients/{client}/campaigns/{slug}/campaign.yaml"
    state["ad_account_id"] = account
    if not isinstance(state.get("creatives"), list):
        state["creatives"] = []
    if not isinstance(state.get("ads"), list):
        state["ads"] = []
    if not isinstance(state.get("campaign"), dict):
        state["campaign"] = {}
    if not isinstance(state.get("adset"), dict):
        state["adset"] = {}

    pending = 0
    if not object_id(state.get("campaign")):
        pending += 1
    if not object_id(state.get("adset")):
        pending += 1
    for creative in creatives:
        saved = find_named(state["creatives"], check.as_text(creative.get("name")))
        if not object_id(saved):
            pending += 1
    for ref, args in plan["ad_cmds"]:
        saved = find_named(state["ads"], args[args.index("--name") + 1])
        if not object_id(saved):
            pending += 1
    if pending == 0:
        campaign_id = object_id(state.get("campaign"))
        print(f"Already launched. Campaign {campaign_id} is in state.json. Nothing new was created.")
        print(ads_manager_link(account, campaign_id))
        print("Everything is PAUSED. Start it yourself in Ads Manager.")
        return 0

    started = time.monotonic()
    log_event(log_path, {
        "kind": "launch_start",
        "client": client,
        "slug": slug,
        "spec_path": state["spec_path"],
        "ad_account_id": account,
    })

    def stop(final_state: str) -> int:
        have = 0
        if object_id(state.get("campaign")):
            have += 1
        if object_id(state.get("adset")):
            have += 1
        have += sum(1 for item in state["creatives"] if object_id(item))
        have += sum(1 for item in state["ads"] if object_id(item))
        finish(log_path, started, steps_total, have, final_state if have else "failed")
        print("Launch stopped. Run the same command again to continue from state.json.")
        return 1

    campaign_id = object_id(state.get("campaign"))
    if not campaign_id:
        campaign_id = run_create(client, account, "campaign_create", plan["campaign_args"], log_path)
        if not campaign_id:
            return stop("failed")
        state["campaign"] = {
            "name": check.as_text(campaign.get("name")),
            "id": campaign_id,
            "command": format_cmd(meta_argv(client, account, plan["campaign_args"])),
            "created_at": now(),
        }
        save_state(state_path, state)
        print(f"Campaign {campaign_id}")
    else:
        print(f"Campaign {campaign_id} already in state.json.")

    adset_id = object_id(state.get("adset"))
    if not adset_id:
        args = list(plan["adset_args"])
        args[args.index("<campaign id>")] = campaign_id
        adset_id = run_create(client, account, "adset_create", args, log_path)
        if not adset_id:
            return stop("partial")
        state["adset"] = {
            "name": check.as_text(adset.get("name")),
            "id": adset_id,
            "command": format_cmd(meta_argv(client, account, args)),
            "created_at": now(),
        }
        save_state(state_path, state)
        print(f"Ad set {adset_id}")
    else:
        print(f"Ad set {adset_id} already in state.json.")

    creative_ids: dict[str, str] = {}
    for creative, args in zip(creatives, plan["creative_cmds"]):
        name = check.as_text(creative.get("name"))
        saved = find_named(state["creatives"], name)
        if object_id(saved):
            creative_ids[name] = object_id(saved)
            print(f"Creative {name} {creative_ids[name]} already in state.json.")
            continue
        new_id = run_create(client, account, "creative_create", args, log_path)
        if not new_id:
            return stop("partial")
        creative_ids[name] = new_id
        remember(state["creatives"], {
            "name": name,
            "id": new_id,
            "command": format_cmd(meta_argv(client, account, args)),
            "created_at": now(),
        })
        save_state(state_path, state)
        print(f"Creative {name} {new_id}")

    for ref, template in plan["ad_cmds"]:
        args = list(template)
        name = args[args.index("--name") + 1]
        saved = find_named(state["ads"], name)
        if object_id(saved):
            print(f"Ad {name} {object_id(saved)} already in state.json.")
            continue
        creative_id = creative_ids.get(ref, "")
        if not creative_id:
            print(f"Ad '{name}' has no creative id for '{ref}'.")
            return stop("partial")
        args[args.index("<ad set id>")] = adset_id
        placeholder = f"<creative id for {ref}>"
        args[args.index(placeholder)] = creative_id
        new_id = run_create(client, account, "ad_create", args, log_path)
        if not new_id:
            return stop("partial")
        remember(state["ads"], {
            "name": name,
            "creative_id": creative_id,
            "id": new_id,
            "command": format_cmd(meta_argv(client, account, args)),
            "created_at": now(),
        })
        save_state(state_path, state)
        print(f"Ad {name} {new_id}")

    state["completed_at"] = now()
    save_state(state_path, state)
    have = 2 + len(state["creatives"]) + len(state["ads"])
    finish(log_path, started, steps_total, have, "all_paused")
    print(ads_manager_link(account, campaign_id))
    print("Everything is PAUSED. Start it yourself in Ads Manager. This toolkit cannot start it, and it cannot pause it.")
    return 0


def main(argv: list[str]) -> int:
    if not argv or argv[0] in {"-h", "--help"}:
        return usage()
    if argv[0] not in {"--dry-run", "--confirm"} or len(argv) != 3:
        return usage()
    mode, client, slug = argv
    if not CLIENT_RE.fullmatch(client) or not SLUG_RE.fullmatch(slug):
        print("Client or campaign name is not valid. Client folders use letters, numbers, - and _. Campaign folders use lowercase letters, numbers, and -.", file=sys.stderr)
        return 2
    campaign_dir = campaign_dir_for(client, slug)
    spec_path = campaign_dir / "campaign.yaml"
    if not spec_path.is_file():
        print(f"No campaign.yaml at clients/{client}/campaigns/{slug}/. Scaffold one first.")
        return 1
    check = load_check()
    spec = check.parse_spec(spec_path.read_text(encoding="utf-8"))
    env = check.load_env(ROOT / "clients" / client / ".env")
    account = account_id(check, spec, env)
    if not check.real_account(account):
        print(f"Ad account id is still a placeholder. Set ad_account_id in the spec or META_ADS_ACCOUNT_ID in clients/{client}/.env.")
        return 1
    plan = build_plan(check, spec, campaign_dir, env, account)
    plan["check"] = check
    if plan["money_problem"]:
        print(plan["money_problem"])
        return 1
    if mode == "--dry-run":
        upload_problem = ensure_placement_assets(
            check, plan["creatives"], campaign_dir, env, account, None, upload=False
        )
        if upload_problem:
            print(upload_problem)
            return 1
        plan = build_plan(check, spec, campaign_dir, env, account)
        plan["check"] = check
        print_plan(client, plan)
        return 0

    gaps = copy_gaps(check, plan["creatives"])
    if gaps:
        for line in gaps:
            print(line)
        return 1
    checked = subprocess.run([str(ROOT / "bin" / "check"), client, slug])
    if checked.returncode != 0:
        return checked.returncode
    upload_problem = ensure_placement_assets(
        check, plan["creatives"], campaign_dir, env, account, campaign_dir / "launch.log"
    )
    if upload_problem:
        print(upload_problem)
        return 1
    plan = build_plan(check, spec, campaign_dir, env, account)
    plan["check"] = check
    state = load_state(campaign_dir / "state.json")
    return launch(client, slug, plan, state)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
