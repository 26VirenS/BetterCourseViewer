#!/bin/bash
# The website's sources that live on the development branch (site/: the landing page and its pictures, the Report a
# bug page, the Worker that answers it, the site's wrangler.jsonc and README) laid over the site branch, which is
# what Cloudflare deploys, with Simpl for Mac's download address (/download/mac-app) pointed at its newest release.
# Everything else on the site branch — the privacy policy, the Safari app's update feed and download address
# (scripts/release-mac-app.sh) — is left as it is. Nothing is pushed when nothing changed. Run by the Site workflow
# (site/ changed on the default branch, or a Simpl for Mac release) and by the Package workflow after the Mac app's
# job; it can be run by hand from the repository root.
#
#   GH_TOKEN / the checkout's credentials   push access to the site branch (the workflow's token)
set -euo pipefail
cd "$(dirname "$0")/.."
[ -d site ] || { echo "no site/ here: nothing to publish"; exit 0; }

git fetch origin site:refs/remotes/origin/site
rm -rf build/site-sync
git worktree prune
git worktree add build/site-sync origin/site
cp -R site/. build/site-sync/
# the landing page's "Does it work with my school?" box reads the extension's own school list (the same one its setup
# searches), copied as it is at each publish so the two never drift
mkdir -p build/site-sync/public/data
cp extension/data/schools.json build/site-sync/public/data/schools.json
# Simpl Community's previews draw a theme with the extension's own theme code (its shades, its drawn scenes), copied
# the same way, so a theme looks on the website as it will in Simpl
mkdir -p build/site-sync/public/js
cp extension/lib/theme.js build/site-sync/public/js/theme.js
# Simpl for Mac's download address (the landing page's Download for Mac → Mac App): the newest mac-v* release's zip,
# beside the Safari app's /download/mac that scripts/release-mac-app.sh keeps; and its update feed, /app/mac-latest.json
# (the app's Updater.swift reads it): that release's version, zip, SHA-256 and size. Asked of GitHub when a token is at
# hand.
if command -v gh >/dev/null 2>&1 && [ -n "${GH_TOKEN:-}" ]; then
  REPO="${GITHUB_REPOSITORY:-26VirenS/BetterCourseViewer}"
  # (1.3.226) The feed names the newest release proper: a beta (a pre-release) reaches only a Mac with Get beta updates
# on, through the beta feed below. (1.3.207 to 1.3.225 it named the newest of all, never asked for.) /download/mac-app
# is the newest release proper too.
# (1.3.152) every update file's signature beside it (scripts/sign-releases.py, with the UPDATE_SIGNING_KEY secret)
  # before the feeds below name it — a release made since the last run, and any file replaced since it was signed. The
  # apps install only a signed file; Simpl for Windows reads GitHub's releases itself and takes one once it is signed.
  python3 scripts/sign-releases.py || echo "⚠ update signing failed: the feeds are written all the same, and the apps wait"
  # (the highest version, as numbers: GitHub's own order put mac-v1.2.10 after mac-v1.2.3)
  MAC_REL="$(gh api "repos/$REPO/releases?per_page=100" --jq '[.[] | select((.draft | not) and (.prerelease | not) and (.tag_name | startswith("mac-v")))] | sort_by(.tag_name | ltrimstr("mac-v") | split(".") | map(tonumber? // 0)) | last' 2>/dev/null || true)"
  MAC_TAG="$(printf '%s' "$MAC_REL" | python3 -c 'import json,sys; d=json.loads(sys.stdin.read() or "null"); print(d["tag_name"] if d else "")' 2>/dev/null || true)"
  # (1.3.72) the newest Critical Update (a mac-v* release whose notes carry the mark): both feeds name it, and a Mac on
  # an older version installs the feed's newest at its next check, whatever its settings (Updater.swift)
  CRITICAL="$(gh api "repos/$REPO/releases?per_page=100" --jq '[.[] | select((.draft | not) and (.prerelease | not) and (.tag_name | startswith("mac-v")) and ((.body // "") | contains("<!-- simpl-critical -->")))] | sort_by(.tag_name | ltrimstr("mac-v") | split(".") | map(tonumber? // 0)) | last | (.tag_name // "") | ltrimstr("mac-v")' 2>/dev/null || true)"
  [ -n "$CRITICAL" ] && echo "Critical Update: $CRITICAL"
  if [ -n "$MAC_TAG" ]; then
    MAC_ZIP="https://github.com/$REPO/releases/download/$MAC_TAG/Simpl-Mac-${MAC_TAG#mac-v}.zip"
    REDIRECTS=build/site-sync/public/_redirects
    { grep -v '^/download/mac-app ' "$REDIRECTS" 2>/dev/null || true; echo "/download/mac-app $MAC_ZIP 302"; } > "$REDIRECTS.new"
    mv "$REDIRECTS.new" "$REDIRECTS"
    echo "/download/mac-app → $MAC_TAG"
    mkdir -p build/site-sync/public/app
    printf '%s' "$MAC_REL" | python3 -c '
import json, sys
rel, repo = json.loads(sys.stdin.read()), sys.argv[1]
tag = rel["tag_name"]; version = tag[len("mac-v"):]
asset = next((a for a in rel.get("assets", []) if a.get("name") == f"Simpl-Mac-{version}.zip"), None)
if not asset: sys.exit("no zip on " + tag)
digest = asset.get("digest") or ""
feed = {
  "version": version,
  "url": asset["browser_download_url"],
  "sha256": digest[7:] if digest.startswith("sha256:") else "",
  "size": asset.get("size"),
  "minimumOS": "14.0",
  "notes": rel.get("html_url") or f"https://github.com/{repo}/releases/tag/{tag}",
  "published": rel.get("published_at"),
  "beta": bool(rel.get("prerelease")),
}
if len(sys.argv) > 2 and sys.argv[2]: feed["criticalVersion"] = sys.argv[2]
json.dump(feed, open("build/site-sync/public/app/mac-latest.json", "w"), indent=2)
print("/app/mac-latest.json → " + version + (" (beta)" if feed["beta"] else ""))
' "$REPO" "$CRITICAL" || echo "no Simpl for Mac feed written"
  fi
  # The Safari app (Simpl Courses for Mac, the extension's own): /download/mac at the newest v* release with its zip,
  # kept as scripts/release-mac-app.sh writes it, here too so the site always catches up (a release published, promoted,
  # edited or deleted by hand; the hourly run). (2.99.155) Its update feed, /app/latest.json, names that release proper
  # too, as scripts/release-mac-app.sh writes it: a beta only for an app with Get beta updates on (the beta feed below).
  # (2.99.133 to 2.99.154 it was a copy of the beta feed, never asked for.)
  SAFARI_REL="$(gh api "repos/$REPO/releases?per_page=100" --jq '[.[] | select((.draft | not) and (.prerelease | not) and (.tag_name | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$")) and any(.assets[]; .name | startswith("Simpl-Courses-Mac-")))] | sort_by(.tag_name | ltrimstr("v") | split(".") | map(tonumber? // 0)) | last' 2>/dev/null || true)"
  if [ -n "$SAFARI_REL" ] && [ "$SAFARI_REL" != "null" ]; then
    mkdir -p build/site-sync/public/app
    printf '%s' "$SAFARI_REL" | python3 -c '
import json, sys
rel = json.loads(sys.stdin.read())
tag = rel["tag_name"]; version = tag[1:]
asset = next((a for a in rel.get("assets", []) if a.get("name") == f"Simpl-Courses-Mac-{version}.zip"), None)
if not asset: sys.exit("no Safari app zip on " + tag)
open("build/site-sync/safari-zip", "w").write(asset["browser_download_url"])
digest = asset.get("digest") or ""
if not digest.startswith("sha256:"): sys.exit("no checksum for " + asset["name"] + ": /app/latest.json left as it is")
json.dump({
    "version": version,
    "url": asset["browser_download_url"],
    "sha256": digest[7:],
    "size": asset.get("size"),
    "minimumOS": "13.0",
    "notes": rel.get("html_url") or f"https://github.com/{sys.argv[1]}/releases/tag/{tag}",
    "published": rel.get("published_at"),
    "beta": False,
}, open("build/site-sync/public/app/latest.json", "w"), indent=2)
print("/app/latest.json → " + version)
' "$REPO" || echo "no Safari app download written"
    if [ -s build/site-sync/safari-zip ]; then
      REDIRECTS=build/site-sync/public/_redirects
      { grep -v '^/download/mac ' "$REDIRECTS" 2>/dev/null || true; echo "/download/mac $(cat build/site-sync/safari-zip) 302"; } > "$REDIRECTS.new"
      mv "$REDIRECTS.new" "$REDIRECTS"
      echo "/download/mac → $(cat build/site-sync/safari-zip)"
      rm -f build/site-sync/safari-zip
    fi
  fi
  # (2.99.38) the Safari app's beta feed, /app/latest-beta.json, for a Simpl Courses with Get beta updates on: the newest
  # v* release with the app's zip of all, a beta (a pre-release) or not — so a beta Mac also moves on to a release newer
  # than its beta. /download/mac and /app/latest.json never name a beta (above).
  # (2.99.166) and its canary feed, /app/latest-canary.json, for one with Developer ▸ Get canary updates on: the newest of
  # all, a canary (a pre-release named "canary") too — which the beta feed passes over
  for CH in beta canary; do
  if [ "$CH" = "beta" ]; then ONLY='and ((.name // "") | test("\\bcanary\\b"; "i") | not)'; else ONLY=''; fi
  SAFARI_BETA="$(gh api "repos/$REPO/releases?per_page=100" --jq '[.[] | select((.draft | not) and (.tag_name | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$")) and any(.assets[]; .name | startswith("Simpl-Courses-Mac-")) '"$ONLY"')] | sort_by(.tag_name | ltrimstr("v") | split(".") | map(tonumber? // 0)) | last' 2>/dev/null || true)"
  if [ -n "$SAFARI_BETA" ] && [ "$SAFARI_BETA" != "null" ]; then
    mkdir -p build/site-sync/public/app
    printf '%s' "$SAFARI_BETA" | python3 -c '
import json, re, sys
rel, repo = json.loads(sys.stdin.read()), sys.argv[1]
tag = rel["tag_name"]; version = tag[1:]
asset = next((a for a in rel.get("assets", []) if a.get("name") == f"Simpl-Courses-Mac-{version}.zip"), None)
if not asset: sys.exit("no Safari app zip on " + tag)
digest = asset.get("digest") or ""
ch = sys.argv[2]
if not digest.startswith("sha256:"): sys.exit("no checksum for " + asset["name"] + f": /app/latest-{ch}.json left as it is")
json.dump({
    "version": version,
    "url": asset["browser_download_url"],
    "sha256": digest[7:],
    "size": asset.get("size"),
    "minimumOS": "13.0",
    "notes": rel.get("html_url") or f"https://github.com/{repo}/releases/tag/{tag}",
    "published": rel.get("published_at"),
    "beta": bool(rel.get("prerelease")),
    "canary": bool(re.search(r"\bcanary\b", rel.get("name") or "", re.I)),
}, open(f"build/site-sync/public/app/latest-{ch}.json", "w"), indent=2)
print(f"/app/latest-{ch}.json → " + version + (" (beta)" if rel.get("prerelease") else ""))
' "$REPO" "$CH" || echo "no Safari app $CH feed written"
  fi
  done
  # (2.99.133) every version of the Safari app published, newest first, for its Developer section's rollback
  # (/app/safari-versions.json): every v* release with the app's zip, a beta too, across all GitHub's pages of releases —
  # the app read only the first 40 releases, which the Mac's and Windows' share, so only the last few were offered
  SAFARI_ALL="$(gh api --paginate "repos/$REPO/releases?per_page=100" --jq '.[] | select((.draft | not) and (.tag_name | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$")) and any(.assets[]; .name | startswith("Simpl-Courses-Mac-")))' 2>/dev/null || true)"
  if [ -n "$SAFARI_ALL" ]; then
    mkdir -p build/site-sync/public/app
    printf '%s' "$SAFARI_ALL" | python3 -c '
import json, sys
dec, text, i, seen, out = json.JSONDecoder(), sys.stdin.read(), 0, set(), []
while i < len(text):
    while i < len(text) and text[i].isspace(): i += 1
    if i >= len(text): break
    rel, i = dec.raw_decode(text, i)
    version = rel["tag_name"][1:]
    asset = next((a for a in rel.get("assets", []) if a.get("name") == f"Simpl-Courses-Mac-{version}.zip"), None)
    if not asset or version in seen: continue
    seen.add(version)
    digest = asset.get("digest") or ""
    out.append({"version": version, "url": asset["browser_download_url"], "sha256": digest[7:] if digest.startswith("sha256:") else None,
                "size": asset.get("size"), "published": rel.get("published_at"), "beta": bool(rel.get("prerelease"))})
out.sort(key=lambda r: [int(p) if p.isdigit() else 0 for p in r["version"].split(".")], reverse=True)
if not out: sys.exit("no Safari app versions found")
json.dump({"versions": out}, open("build/site-sync/public/app/safari-versions.json", "w"), indent=1)
newest, oldest = out[0]["version"], out[-1]["version"]
print(f"/app/safari-versions.json → {len(out)} versions, {newest} to {oldest}")
' || echo "no Safari app version list written"
  fi
  # (1.3.17) the beta feed, /app/mac-beta.json, for Macs with Get beta updates on: the newest mac-v* release of all, a
  # beta (a pre-release) or not — so a beta Mac also moves on to a release newer than its beta
  # (1.3.241) and its canary feed, /app/mac-canary.json, for Macs with Developer ▸ Get canary updates on: the newest of
  # all, a canary (a pre-release named "canary") too — which the beta feed passes over
  for CH in beta canary; do
  if [ "$CH" = "beta" ]; then ONLY='and ((.name // "") | test("\\bcanary\\b"; "i") | not)'; else ONLY=''; fi
  BETA_REL="$(gh api "repos/$REPO/releases?per_page=100" --jq '[.[] | select((.draft | not) and (.tag_name | startswith("mac-v")) '"$ONLY"')] | sort_by(.tag_name | ltrimstr("mac-v") | split(".") | map(tonumber? // 0)) | last' 2>/dev/null || true)"
  if [ -n "$BETA_REL" ] && [ "$BETA_REL" != "null" ]; then
    mkdir -p build/site-sync/public/app
    printf '%s' "$BETA_REL" | python3 -c '
import json, re, sys
rel, repo = json.loads(sys.stdin.read()), sys.argv[1]
tag = rel["tag_name"]; version = tag[len("mac-v"):]
asset = next((a for a in rel.get("assets", []) if a.get("name") == f"Simpl-Mac-{version}.zip"), None)
if not asset: sys.exit("no zip on " + tag)
digest = asset.get("digest") or ""
feed = {
  "version": version,
  "url": asset["browser_download_url"],
  "sha256": digest[7:] if digest.startswith("sha256:") else "",
  "size": asset.get("size"),
  "minimumOS": "14.0",
  "notes": rel.get("html_url") or f"https://github.com/{repo}/releases/tag/{tag}",
  "published": rel.get("published_at"),
  "beta": bool(rel.get("prerelease")),
}
if len(sys.argv) > 2 and sys.argv[2]: feed["criticalVersion"] = sys.argv[2]
ch = sys.argv[3]
feed["canary"] = bool(re.search(r"\bcanary\b", rel.get("name") or "", re.I))
json.dump(feed, open(f"build/site-sync/public/app/mac-{ch}.json", "w"), indent=2)
print(f"/app/mac-{ch}.json → " + version + (" (beta)" if feed["beta"] else ""))
' "$REPO" "$CRITICAL" "$CH" || echo "no Simpl for Mac $CH feed written"
  fi
  done
  # (1.3.209) the test channel's feed, /app/test/<key>.json, for the Macs that joined it (Developer ▸ Updates ▸ Test
  # Builds, with its code — mac/Simpl/Support/Updater.swift TestChannel): the newest of the test builds (mac-test-v*,
  # a tag no other feed reads) and every mac-v* release, a beta or not. The key is a hash of the code; the code itself
  # is in no file anywhere.
  TEST_CHANNEL=5bb9622dc6e931d2543c3d247ee72208
  TEST_REL="$(gh api "repos/$REPO/releases?per_page=100" --jq '[.[] | select((.draft | not) and ((.tag_name | startswith("mac-v")) or (.tag_name | startswith("mac-test-v"))))] | sort_by(.tag_name | sub("^mac-(test-)?v"; "") | split(".") | map(tonumber? // 0)) | last' 2>/dev/null || true)"
  if [ -n "$TEST_REL" ] && [ "$TEST_REL" != "null" ]; then
    mkdir -p build/site-sync/public/app/test
    printf '%s' "$TEST_REL" | python3 -c '
import json, re, sys
rel, repo, channel = json.loads(sys.stdin.read()), sys.argv[1], sys.argv[2]
tag = rel["tag_name"]; version = re.sub(r"^mac-(test-)?v", "", tag)
asset = next((a for a in rel.get("assets", []) if a.get("name") == f"Simpl-Mac-{version}.zip"), None)
if not asset: sys.exit("no zip on " + tag)
digest = asset.get("digest") or ""
feed = {
  "version": version,
  "url": asset["browser_download_url"],
  "sha256": digest[7:] if digest.startswith("sha256:") else "",
  "size": asset.get("size"),
  "minimumOS": "14.0",
  "notes": rel.get("html_url") or f"https://github.com/{repo}/releases/tag/{tag}",
  "published": rel.get("published_at"),
  "beta": bool(rel.get("prerelease")),
  "test": tag.startswith("mac-test-v"),
}
if len(sys.argv) > 3 and sys.argv[3]: feed["criticalVersion"] = sys.argv[3]
json.dump(feed, open(f"build/site-sync/public/app/test/{channel}.json", "w"), indent=2)
print("/app/test/(the channel).json → " + version + (" (a test build)" if feed["test"] else ""))
' "$REPO" "$TEST_CHANNEL" "$CRITICAL" || echo "no test channel feed written"
  fi
  # Simpl for Windows (a beta: the landing page's Windows button), /download/windows: the newest windows-fluent-v*
  # release's installer, Simpl-Setup.exe (every one of them is a pre-release, the app's previews)
  WIN_EXE="$(gh api "repos/$REPO/releases?per_page=100" --jq '[.[] | select((.draft | not) and (.tag_name | test("^windows-fluent-v[0-9]+$")) and any(.assets[]; .name == "Simpl-Setup.exe"))] | sort_by(.tag_name | ltrimstr("windows-fluent-v") | tonumber) | last | (.assets // [] | map(select(.name == "Simpl-Setup.exe")) | first | .browser_download_url) // ""' 2>/dev/null || true)"
  if [ -n "$WIN_EXE" ]; then
    REDIRECTS=build/site-sync/public/_redirects
    { grep -v '^/download/windows ' "$REDIRECTS" 2>/dev/null || true; echo "/download/windows $WIN_EXE 302"; } > "$REDIRECTS.new"
    mv "$REDIRECTS.new" "$REDIRECTS"
    echo "/download/windows → $WIN_EXE"
  fi
  # Simpl for Windows' Critical Update feed, /app/windows-latest.json, which the app reads every five minutes between
  # its hourly looks at GitHub's releases (windows/SimplFluent/Support/Updates.cs, LookForCritical) — a file here, so
  # those looks never count against the sixty requests an hour GitHub's API allows a network without signing in: the
  # newest windows-fluent run, a beta's too, and the newest Critical Update's (a release whose notes carry the mark) of
  # the usual releases and of all. The releases read as the app reads them (UpdatesChoice.cs): a beta by its tag or its
  # title, a run published both as a beta and as a usual release counted once, as the usual one.
  WIN_RELS="$(gh api "repos/$REPO/releases?per_page=100" 2>/dev/null || true)"
  if [ -n "$WIN_RELS" ]; then
    mkdir -p build/site-sync/public/app
    printf '%s' "$WIN_RELS" | python3 -c '
import json, re, sys
tags = re.compile(r"^windows-fluent-(beta-|canary-)?v(\d+)$")
runs = {}
canaries = []
for r in json.loads(sys.stdin.read() or "[]"):
    m = tags.match(r.get("tag_name") or "")
    if r.get("draft") or not m: continue
    run = int(m.group(2))
    # (0.3.121) a canary (windows-fluent-canary-v<run>) only for a copy with Developer ▸ Get canary updates on
    if m.group(1) == "canary-": canaries.append(run); continue
    beta = bool(m.group(1)) or re.search(r"\bbeta\b", r.get("name") or "", re.I) is not None
    if run in runs and not runs[run][0]: continue
    runs[run] = (beta, "<!-- simpl-critical -->" in (r.get("body") or ""))
if not runs: sys.exit("no Simpl for Windows release")
def newest(usual, critical):
    found = [run for run, (beta, crit) in runs.items() if (not usual or not beta) and (not critical or crit)]
    return max(found) if found else None
feed = {"newest": newest(True, False), "newestBeta": newest(False, False), "critical": newest(True, True), "criticalBeta": newest(False, True)}
feed["newestCanary"] = max([x for x in [feed["newestBeta"]] + canaries if x is not None], default=None)
json.dump(feed, open("build/site-sync/public/app/windows-latest.json", "w"), indent=2)
print("/app/windows-latest.json → " + json.dumps(feed))
' || echo "no Simpl for Windows feed written"
  fi
fi
(
  cd build/site-sync
  git config user.name "github-actions[bot]"
  git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
  git add -A
  if git diff --cached --quiet; then
    echo "the site branch already has site/ as it is here"
    exit 0
  fi
  git diff --cached --stat
  git commit -q -m "Site: the sources from the development branch (${GITHUB_SHA:-$(git -C .. rev-parse --short HEAD)})"
  pushed=0
  for d in 0 2 4 8; do
    if [ "$d" -gt 0 ]; then sleep "$d"; git pull -q --rebase origin site; fi
    if git push origin HEAD:site; then pushed=1; break; fi
  done
  [ "$pushed" = 1 ] || { echo "could not push the site branch"; exit 1; }
)
git worktree remove --force build/site-sync
echo "✅ the site branch carries site/"
