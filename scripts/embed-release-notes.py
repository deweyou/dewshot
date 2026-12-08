#!/usr/bin/env python3

import argparse
from html import escape
from html.parser import HTMLParser
from pathlib import Path
import xml.etree.ElementTree as ET


SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
XML_LANG = "{http://www.w3.org/XML/1998/namespace}lang"
WEBSITE = Path(__file__).resolve().parent.parent / "website/public"
NOTE_TAGS = {"p", "ul", "ol", "li", "strong", "em", "code"}


class ReleaseNotes(HTMLParser):
    def __init__(self, article_id):
        super().__init__()
        self.article_id = article_id
        self.in_release = False
        self.in_notes = False
        self.html = []
        self.text = []
        self.blocks = 0

    def handle_starttag(self, tag, attrs):
        attributes = dict(attrs)
        if tag == "article":
            self.in_release = attributes.get("id") == self.article_id
        if self.in_notes:
            if tag not in NOTE_TAGS:
                raise ValueError(f"Unexpected <{tag}> in release notes")
            self.html.append(f"<{tag}>")
        elif self.in_release and tag == "div" and "data-release-notes" in attributes:
            self.in_notes = True
            self.blocks += 1

    def handle_endtag(self, tag):
        if self.in_notes:
            if tag == "div":
                self.in_notes = False
            elif tag in NOTE_TAGS:
                self.html.append(f"</{tag}>")
            else:
                raise ValueError(f"Unexpected </{tag}> in release notes")
        if tag == "article":
            self.in_release = False

    def handle_data(self, data):
        if self.in_notes:
            self.html.append(escape(data))
            self.text.append(data)


def notes_from_page(page, version):
    parser = ReleaseNotes(f"v{version}")
    try:
        parser.feed(page.read_text(encoding="utf-8"))
        parser.close()
        if parser.blocks != 1 or parser.in_notes or not "".join(parser.text).strip():
            raise ValueError(f"Expected one nonempty release notes block for v{version}")
    except ValueError as error:
        raise ValueError(f"{page}: {error}") from error
    return "".join(parser.html).strip()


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

        notes = {
            "en": notes_from_page(WEBSITE / "en/changelog/index.html", args.version),
            "zh-Hans": notes_from_page(WEBSITE / "changelog/index.html", args.version),
        }
    except (OSError, ValueError, ET.ParseError) as error:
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
