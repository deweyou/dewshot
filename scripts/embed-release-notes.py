#!/usr/bin/env python3

import argparse
from html import escape
import json
from pathlib import Path
import xml.etree.ElementTree as ET


SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
XML_LANG = "{http://www.w3.org/XML/1998/namespace}lang"
CHANGELOG = Path(__file__).resolve().parent.parent / "website/app/content/changelog.json"


def notes_for_version(version):
    entries = json.loads(CHANGELOG.read_text(encoding="utf-8"))
    matches = [entry for entry in entries if entry["version"] == version]
    if len(matches) != 1:
        raise ValueError(f"Expected one changelog entry for v{version} in {CHANGELOG}")

    notes = {}
    for language in ("en", "zh-Hans"):
        copy = matches[0]["notes"][language]
        summary, changes, requirements = copy.get("summary", "").strip(), copy["changes"], copy.get("requirements")
        if (not summary and not changes) or not all(change.strip() for change in changes):
            raise ValueError(f"Missing {language} release notes for v{version}")
        notes[language] = f"<p>{escape(summary)}</p>" if summary else ""
        if changes:
            bullets = "".join(f"<li>{escape(change)}</li>" for change in changes)
            notes[language] += f"<ul>{bullets}</ul>"
        if requirements:
            notes[language] += f"<p>{escape(requirements)}</p>"
    return notes


def main():
    parser = argparse.ArgumentParser(
        description="Embed localized website release notes in a staging appcast before signing."
    )
    parser.add_argument("appcast", type=Path)
    parser.add_argument("version")
    parser.add_argument("build")
    args = parser.parse_args()

    ET.register_namespace("sparkle", SPARKLE)
    try:
        feed = ET.parse(args.appcast)
        items = [
            item for item in feed.findall("./channel/item")
            if item.findtext(f"{{{SPARKLE}}}shortVersionString") == args.version
            and item.findtext(f"{{{SPARKLE}}}version") == args.build
        ]
        if len(items) != 1:
            raise ValueError(f"Expected one appcast item for {args.version} ({args.build})")

        notes = notes_for_version(args.version)
    except (OSError, ValueError, KeyError, TypeError, AttributeError, ET.ParseError) as error:
        parser.exit(1, f"{error}\n")

    item = items[0]
    for description in item.findall("description"):
        item.remove(description)
    for language, html in notes.items():
        ET.SubElement(item, "description", {XML_LANG: language}).text = html

    # ElementTree drops the old Sparkle signature comment. The caller signs this file again.
    ET.indent(feed)
    feed.write(args.appcast, encoding="utf-8", xml_declaration=True)


if __name__ == "__main__":
    main()
