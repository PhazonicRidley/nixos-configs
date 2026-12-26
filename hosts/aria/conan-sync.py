"""Copy libhal's conan recipes from JFrog to our own conan server.

Only adds what is missing: nothing is ever deleted, and JFrog is only read from.
Files are copied over the servers' REST API as they are, so no recipe code runs here.
"""

import argparse
import base64
import configparser
import hashlib
import json
import os
import re
import shutil
import sys
import tempfile
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from fnmatch import fnmatch
from urllib.parse import quote

SRC = "https://libhal.jfrog.io/artifactory/api/conan/trunk-conan"
DST = "http://127.0.0.1:9300"
MANIFEST = "conanmanifest.txt"


def request(url, method="GET", data=None, headers=None):
    """Open a URL. Retries reads when the server is busy or the connection drops."""
    tries = 4 if method == "GET" else 1
    for attempt in range(1, tries + 1):
        req = urllib.request.Request(url, data=data, method=method, headers=headers or {})
        try:
            return urllib.request.urlopen(req, timeout=120)
        except urllib.error.HTTPError as e:
            if attempt == tries or (e.code < 500 and e.code != 429):
                raise
        except (urllib.error.URLError, TimeoutError):
            if attempt == tries:
                raise
        time.sleep(2**attempt)


def get_json(url, missing=None):
    """Fetch JSON, or return `missing` on a 404."""
    try:
        with request(url) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        if e.code == 404 and missing is not None:
            return missing
        raise


def recipe_path(ref):
    """name/version[@user/channel] -> the path the API uses."""
    name_version, _, user_channel = ref.partition("@")
    return "/v2/conans/" + quote(f"{name_version}/{user_channel or '_/_'}")


def revisions(server, path, **kwargs):
    """Revision ids at a recipe or package path, newest first."""
    found = get_json(f"{server}{path}/revisions", **kwargs)["revisions"]
    return [r["revision"] for r in found]


def copy_revision(path, auth):
    """Copy every file of one recipe or package revision. Returns the bytes copied."""
    files = list(get_json(f"{SRC}{path}/files")["files"])
    if MANIFEST not in files:
        raise RuntimeError("incomplete on JFrog (no manifest)")
    # The server lists a revision once its manifest arrives, so send that last:
    # an interrupted copy stays invisible and is redone on the next run.
    files.sort(key=lambda f: f == MANIFEST)
    total = 0
    for name in files:
        url = f"{path}/files/{quote(name)}"
        with tempfile.TemporaryFile() as tmp:
            with request(SRC + url) as r:
                shutil.copyfileobj(r, tmp)
                size, expected = r.headers["Content-Length"], r.headers["X-Checksum-Sha256"]
            length = tmp.tell()
            if size is not None and int(size) != length:
                raise RuntimeError(f"{name}: download was cut short")
            tmp.seek(0)
            if expected and hashlib.file_digest(tmp, "sha256").hexdigest() != expected:
                raise RuntimeError(f"{name}: checksum mismatch")
            tmp.seek(0)
            headers = {**auth, "Content-Length": str(length), "Content-Type": "application/octet-stream"}
            request(DST + url, "PUT", tmp, headers).close()
        total += length
    return total


def check_recipe(ref, prebuilt):
    """Returns (items to copy, packages to check) for a version's newest recipe revision."""
    path = recipe_path(ref)
    newest = revisions(SRC, path)[0]
    recipe = f"{path}/revisions/{newest}"
    here = revisions(DST, path, missing={"revisions": []})
    todo = [] if newest in here else [(ref, recipe)]
    pids = get_json(f"{SRC}{recipe}/search", missing={}) if prebuilt else []
    return todo, [(f"{ref}:{pid}", f"{recipe}/packages/{pid}") for pid in pids]


def check_package(label, path):
    """Returns the package's newest revision as a list of items to copy."""
    newest = revisions(SRC, path, missing={"revisions": []})[:1]
    if not newest or newest[0] in revisions(DST, path, missing={"revisions": []}):
        return []
    return [(label, f"{path}/revisions/{newest[0]}")]


def run_all(what, func, items):
    """Run func(*item) for every item, 8 at a time. Returns (results, number of failures)."""
    results = []
    failed = 0
    with ThreadPoolExecutor(8) as pool:
        jobs = [(item[0], pool.submit(func, *item)) for item in items]
        for label, job in jobs:
            try:
                results.append(job.result())
                if what == "copy":
                    print(f"copied {label}", flush=True)
            except Exception as e:
                failed += 1
                print(f"FAILED to {what} {label}: {e}", file=sys.stderr, flush=True)
    return results, failed


def login(conf):
    """Log in as the first user in the conan server's own server.conf."""
    cfg = configparser.ConfigParser(interpolation=None, strict=False, delimiters=(":", "="))
    cfg.optionxform = str
    with open(conf) as f:
        cfg.read_file(f)
    user, password = next(iter(cfg["users"].items()))
    basic = base64.b64encode(f"{user}:{password}".encode()).decode()
    with request(f"{DST}/v2/users/authenticate", headers={"Authorization": f"Basic {basic}"}) as r:
        return {"Authorization": f"Bearer {r.read().decode()}"}


def main():
    global SRC, DST
    p = argparse.ArgumentParser(description="Copy missing conan packages from JFrog to our server.")
    p.add_argument("patterns", nargs="+", help="package names to sync, e.g. 'libhal*' or 'libhal/4.*'")
    p.add_argument("--prebuilt", action="store_true", help="also copy prebuilt packages (much bigger)")
    p.add_argument("--dry-run", action="store_true", help="only list what is missing")
    p.add_argument("--source", default=SRC)
    p.add_argument("--dest", default=DST)
    p.add_argument("--server-conf", default="/var/conan/server.conf", help="where the login is read from")
    args = p.parse_args()
    SRC, DST = args.source.rstrip("/"), args.dest.rstrip("/")

    # Stop here if our server is down or the login is wrong, before doing any work
    try:
        request(f"{DST}/v1/ping").close()
        auth = {} if args.dry_run else login(args.server_conf)
    except (urllib.error.URLError, OSError) as e:
        sys.exit(f"Can't use {DST}: {e}")

    refs = [re.sub(r"@_/_$", "", r) for r in get_json(f"{SRC}/v2/conans/search?q=*")["results"]]
    refs = sorted(r for r in refs if any(fnmatch(r if "/" in pat else r.split("/")[0], pat) for pat in args.patterns))
    if not refs:
        sys.exit("Nothing on JFrog matches those patterns")

    checked, failed = run_all("check", check_recipe, [(r, args.prebuilt) for r in refs])
    recipes = [item for todo, _ in checked for item in todo]
    found, n = run_all("check", check_package, [p for _, pkgs in checked for p in pkgs])
    failed += n
    packages = [item for todo in found for item in todo]
    print(f"{len(refs)} versions on JFrog. Missing here: {len(recipes)} recipes", end="")
    print(f", {len(packages)} prebuilt packages" if args.prebuilt else "", flush=True)

    sizes = []
    if args.dry_run:
        for label, _ in recipes + packages:
            print(f"would copy {label}")
    else:
        # Recipes first: a package is no use without its recipe
        for items in (recipes, packages):
            done, n = run_all("copy", lambda _, path: copy_revision(path, auth), items)
            sizes += done
            failed += n

    print(f"Done: {len(sizes)} copied ({sum(sizes) / 1e6:.1f} MB), {failed} failed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
