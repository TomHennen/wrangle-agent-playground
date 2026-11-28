"""Print `name version published` for the oldest entry in crates.io's update feed.

The feed holds the newest ~100+ versions (the past hour at least); the oldest
of them is still far younger than 7 days, and old enough for the sparse index
to have caught up.
"""
import sys
import xml.etree.ElementTree as ET
from email.utils import parsedate_to_datetime

NS = {"crates": "https://crates.io/"}
items = []
for item in ET.parse(sys.argv[1]).getroot().iter("item"):
    items.append((
        parsedate_to_datetime(item.findtext("pubDate")),
        item.findtext("crates:name", namespaces=NS),
        item.findtext("crates:version", namespaces=NS),
    ))
when, name, version = min(items)
print(name, version, when.isoformat())
