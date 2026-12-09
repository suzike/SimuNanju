#!/usr/bin/env python3
"""Publish the current branch as a GitHub commit + tag + release.

This environment cannot use git transport (SSH key unauthorised, HTTPS reset),
so releases go through the Git Data API. Building the new tree on top of the
previous release tree also preserves that tree's bytes: the local objects store
LF while the published tree stores CRLF, and a naive push would rewrite every
untouched file.

usage: publish_release.py <tag> <base_local_commit> <base_remote_commit> <title> [notes-file]

  <base_local_commit>   local commit whose content equals the previous release
  <base_remote_commit>  the previous release commit SHA on GitHub
  <notes-file>          release notes body (Markdown)
"""
import base64
import json
import os
import subprocess
import sys
import tempfile

OWNER, REPO = "suzike", "SimuNanju"


def run(args):
    # gh writes UTF-8 while this console defaults to GBK.
    p = subprocess.run(args, capture_output=True, encoding="utf-8", errors="replace")
    if p.returncode != 0:
        sys.stderr.write((p.stdout or "") + (p.stderr or ""))
        raise SystemExit("failed: %s" % " ".join(args))
    return (p.stdout or "").strip()


def api(path, method="GET", payload=None):
    args = ["gh", "api", "-X", method, f"repos/{OWNER}/{REPO}/{path}"]
    if payload is None:
        return json.loads(run(args))
    fd, tmp = tempfile.mkstemp(suffix=".json")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(payload, fh, ensure_ascii=False)
        out = run(args + ["--input", tmp])
        return json.loads(out) if out else {}
    finally:
        os.unlink(tmp)


def git(*args, binary=False):
    p = subprocess.run(["git", *args], capture_output=True)
    if p.returncode != 0:
        raise SystemExit("git failed: %s\n%s" % (" ".join(args), p.stderr.decode("utf-8", "replace")))
    return p.stdout if binary else p.stdout.decode("utf-8")


def main(tag, local_base, remote_base, title, notes_file):
    base = api(f"git/commits/{remote_base}")
    base_tree = base["tree"]["sha"]
    print("base tree", base_tree)

    rows = []
    for line in git("diff", "--name-status", local_base, "HEAD").splitlines():
        parts = line.split("\t")
        if len(parts) >= 2:
            rows.append((parts[0].strip(), parts[1].strip()))

    modes = {}
    for line in git("ls-tree", "-r", "HEAD").splitlines():
        meta, _, path = line.partition("\t")
        modes[path] = meta.split()[0]

    entries = []
    for status, path in rows:
        if status == "D":
            entries.append({"path": path, "mode": modes.get(path, "100644"),
                            "type": "blob", "sha": None})
            print("  D", path)
            continue
        raw = git("show", f"HEAD:{path}", binary=True)
        is_binary = path.lower().endswith((".png", ".jpg", ".jpeg", ".gif", ".ico", ".zip"))
        if not is_binary:
            raw = raw.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
        blob = api("git/blobs", "POST", {
            "content": base64.b64encode(raw).decode("ascii"), "encoding": "base64"})
        entries.append({"path": path, "mode": modes.get(path, "100644"),
                        "type": "blob", "sha": blob["sha"]})
        print(f"  {status} {path} ({len(raw)} bytes)")

    tree = api("git/trees", "POST", {"base_tree": base_tree, "tree": entries})
    print("tree", tree["sha"])

    message = git("log", "-1", "--format=%B", "HEAD").rstrip() + \
        f"\n\nPublished through the GitHub API on top of the {tag} predecessor tree."
    commit = api("git/commits", "POST", {
        "message": message, "tree": tree["sha"], "parents": [remote_base]})
    print("commit", commit["sha"])

    tagobj = api("git/tags", "POST", {
        "tag": tag, "message": f"SimuNanju {tag}",
        "object": commit["sha"], "type": "commit"})
    api("git/refs", "POST", {"ref": f"refs/tags/{tag}", "sha": tagobj["sha"]})
    api("git/refs/heads/main", "PATCH", {"sha": commit["sha"], "force": False})
    print("main ->", commit["sha"])

    body = ""
    if notes_file and os.path.isfile(notes_file):
        with open(notes_file, encoding="utf-8") as fh:
            body = fh.read()
    rel = api("releases", "POST", {
        "tag_name": tag, "name": title, "body": body,
        "draft": False, "prerelease": False})
    print("release", rel.get("html_url"))
    return commit["sha"]


if __name__ == "__main__":
    if len(sys.argv) < 5:
        raise SystemExit(__doc__)
    main(sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4],
         sys.argv[5] if len(sys.argv) > 5 else "")
