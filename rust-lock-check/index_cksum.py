"""Print the crates.io sparse-index `cksum` for `name version`, or nothing."""
import json
import sys
import urllib.error
import urllib.request

name, version = sys.argv[1], sys.argv[2]
n = name.lower()
path = {1: "1/" + n, 2: "2/" + n, 3: "3/" + n[0] + "/" + n}.get(len(n), n[:2] + "/" + n[2:4] + "/" + n)
req = urllib.request.Request("https://index.crates.io/" + path,
                             headers={"User-Agent": "wrangle-cargo-lock-check-evidence"})
try:
    body = urllib.request.urlopen(req, timeout=30).read().decode()
except urllib.error.HTTPError as e:
    if e.code != 404:
        raise
    body = ""
for line in body.splitlines():
    entry = json.loads(line)
    if entry["vers"] == version:
        print(entry["cksum"])
