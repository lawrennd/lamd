#!/usr/bin/env python3
"""
Repair the PowerPoint templates that pandoc could not use as a reference doc.

Pandoc needs a template to hold at least one slide, and to have layouts with
certain names and content placeholders. It also copies only some parts of a
template but keeps the links to the rest, and PowerPoint will not open a deck
with a broken link. This adds what is missing, removes the parts pandoc would
leave behind, and keeps everything else as it was. Running it again changes
nothing.

Usage:
    python3 scripts/repair_reference_potx.py

Requires: lxml
"""

import copy
import posixpath
import re
import zipfile
from pathlib import Path
from typing import Callable, Dict, Optional, Tuple

from lxml import etree

INCLUDES = Path(__file__).parent.parent / "lamd" / "includes"

A = "{http://schemas.openxmlformats.org/drawingml/2006/main}"
P = "{http://schemas.openxmlformats.org/presentationml/2006/main}"
R = "{http://schemas.openxmlformats.org/officeDocument/2006/relationships}"
RELATIONSHIP = R[1:-1]
CONTENT_TYPE = "application/vnd.openxmlformats-officedocument.presentationml.%s+xml"
POINT = 12700  # EMU

Box = Tuple[int, int, int, int]  # left, top, width, height in points

EMPTY_SLIDE = (
    '<p:sld xmlns:a="%s" xmlns:p="%s" xmlns:r="%s"><p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/>'
    "<p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/></p:spTree></p:cSld>"
    "<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>" % (A[1:-1], P[1:-1], R[1:-1])
)


class Template:
    """A template held in memory. Parts that are not edited keep their bytes."""

    def __init__(self, path: Path) -> None:
        self.path = path
        with zipfile.ZipFile(path) as package:
            self.order = package.namelist()
            self.parts = {name: package.read(name) for name in self.order}
        self.original = dict(self.parts)

    def read(self, name: str) -> etree._Element:
        return etree.fromstring(self.parts[name])

    def write(self, name: str, root: etree._Element) -> None:
        if name not in self.parts:
            self.order.append(name)
        self.parts[name] = etree.tostring(root, xml_declaration=True, encoding="UTF-8", standalone=True)

    def save(self) -> bool:
        if self.parts == self.original:
            return False
        with zipfile.ZipFile(self.path, "w", zipfile.ZIP_DEFLATED) as package:
            for name in self.order:
                # A fixed date, so that the same repair gives the same file.
                package.writestr(zipfile.ZipInfo(name), self.parts[name], zipfile.ZIP_DEFLATED)
        return True

    # Package plumbing

    def add_content_type(self, name: str, kind: str) -> None:
        types = self.read("[Content_Types].xml")
        override = etree.SubElement(types, etree.QName(etree.QName(types).namespace, "Override"))
        override.set("PartName", "/" + name)
        override.set("ContentType", CONTENT_TYPE % kind)
        self.write("[Content_Types].xml", types)

    def add_relationship(self, source: str, target: str, kind: str) -> str:
        folder, base = posixpath.split(source)
        name = f"{folder}/_rels/{base}.rels"
        if name in self.parts:
            relationships = self.read(name)
        else:
            relationships = etree.Element(
                "{http://schemas.openxmlformats.org/package/2006/relationships}Relationships",
                nsmap={None: "http://schemas.openxmlformats.org/package/2006/relationships"},
            )
        used = {r.get("Id") for r in relationships}
        identifier = next(f"rId{n}" for n in range(1, 10000) if f"rId{n}" not in used)
        relationship = etree.SubElement(relationships, etree.QName(etree.QName(relationships).namespace, "Relationship"))
        relationship.set("Id", identifier)
        relationship.set("Type", f"{RELATIONSHIP}/{kind}")
        relationship.set("Target", posixpath.relpath(target, folder))
        self.write(name, relationships)
        return identifier

    def next_part(self, stem: str) -> str:
        return next(f"{stem}{n}.xml" for n in range(1, 10000) if f"{stem}{n}.xml" not in self.parts)

    def targets(self, part: str) -> Dict[str, Tuple[str, str]]:
        """The kind and path of each part that this one links to, by id."""
        folder, base = posixpath.split(part)
        name = posixpath.join(folder, "_rels", f"{base}.rels")
        links = {}
        for link in self.read(name) if name in self.parts else ():
            if link.get("TargetMode") != "External":
                target = link.get("Target")
                path = target[1:] if target.startswith("/") else posixpath.normpath(posixpath.join(folder, target))
                links[link.get("Id")] = (link.get("Type").rsplit("/", 1)[-1], path)
        return links

    def drop_link(self, part: str, identifier: str) -> None:
        """Remove a link and whatever uses it."""
        folder, base = posixpath.split(part)
        name = f"{folder}/_rels/{base}.rels"
        links = self.read(name)
        for link in [link for link in links if link.get("Id") == identifier]:
            links.remove(link)
        self.write(name, links)
        root = self.read(part)
        for user in [element for element in root.iter() if element.get(f"{R}id") == identifier]:
            parent = user.getparent()
            parent.remove(user)
            if len(parent) == 0 and etree.QName(parent).localname in ("custDataLst", "handoutMasterIdLst"):
                parent.getparent().remove(parent)
        self.write(part, root)

    def drop_what_pandoc_loses(self) -> None:
        """Remove links to parts that pandoc does not copy, then the parts."""
        copied = r"ppt/(presentation|slideMasters/slideMaster1|notesMasters/notesMaster1|slideLayouts/slideLayout\d+)\.xml"
        dropped = False
        for part in [name for name in self.order if re.fullmatch(copied, name)]:
            for identifier, (kind, path) in self.targets(part).items():
                second_master = kind == "slideMaster" and path != "ppt/slideMasters/slideMaster1.xml"
                if part.startswith("ppt/slideLayouts") and second_master:
                    continue  # Goes with its master, below.
                if second_master or kind in ("handoutMaster", "customXml", "commentAuthors", "tags"):
                    self.drop_link(part, identifier)
                    dropped = True
        if dropped:
            self.drop_unreachable()

    def drop_unreachable(self) -> None:
        seen = {"[Content_Types].xml", "_rels/.rels"}
        waiting = [path for _, path in self.targets("").values()]
        while waiting:
            part = waiting.pop()
            if part in seen or part not in self.parts:
                continue
            seen.add(part)
            folder, base = posixpath.split(part)
            seen.add(f"{folder}/_rels/{base}.rels")
            waiting += [path for _, path in self.targets(part).values()]
        types = self.read("[Content_Types].xml")
        for name in [name for name in self.order if name not in seen]:
            self.order.remove(name)
            del self.parts[name]
            for override in [o for o in types if o.get("PartName") == f"/{name}"]:
                types.remove(override)
        self.write("[Content_Types].xml", types)

    # Layouts

    def layout(self, name: str) -> Optional[str]:
        for part in self.order:
            if re.fullmatch(r"ppt/slideLayouts/slideLayout\d+\.xml", part):
                if self.read(part).find(f"{P}cSld").get("name") == name:
                    return part
        return None

    def need_layout(self, name: str) -> str:
        part = self.layout(name)
        if part is None:
            raise ValueError(f'{self.path.name} has no layout named "{name}"')
        return part

    def add_layout(self, source: str, name: str, edit: Optional[Callable[[etree._Element], None]] = None) -> None:
        """Copy a layout under a new name, on the same master, and edit the copy."""
        if self.layout(name) is not None:
            return
        original = self.need_layout(source)
        part = self.next_part("ppt/slideLayouts/slideLayout")
        root = self.read(original)
        root.find(f"{P}cSld").set("name", name)
        for attribute in ("type", "matchingName"):
            root.attrib.pop(attribute, None)
        for extension in root.findall(f".//{P}extLst"):
            extension.getparent().remove(extension)  # Holds an id that must be unique.
        if edit is not None:
            edit(root)
        self.write(part, root)
        self.add_content_type(part, "slideLayout")

        original_rels = original.replace("slideLayouts/", "slideLayouts/_rels/") + ".rels"
        rels = part.replace("slideLayouts/", "slideLayouts/_rels/") + ".rels"
        self.order.append(rels)
        self.parts[rels] = self.parts[original_rels]
        target = next(r.get("Target") for r in self.read(rels) if (r.get("Type") or "").endswith("/slideMaster"))
        master = posixpath.normpath(posixpath.join("ppt/slideLayouts", target))
        identifier = self.add_relationship(master, part, "slideLayout")

        # Layout and master ids share one range and must all differ.
        ids = [int(e.get("id")) for e in self.read("ppt/presentation.xml").iter(f"{P}sldMasterId")]
        for name_ in self.order:
            if re.fullmatch(r"ppt/slideMasters/slideMaster\d+\.xml", name_):
                ids += [int(e.get("id")) for e in self.read(name_).iter(f"{P}sldLayoutId")]
        root = self.read(master)
        entry = etree.SubElement(root.find(f"{P}sldLayoutIdLst"), f"{P}sldLayoutId")
        entry.set("id", str(max(ids) + 1))
        entry.set(f"{R}id", identifier)
        self.write(master, root)

    def edit_layout(self, name: str, edit: Callable[[etree._Element], None]) -> None:
        part = self.need_layout(name)
        root = self.read(part)
        before = etree.tostring(root)
        edit(root)
        if etree.tostring(root) != before:
            self.write(part, root)

    # Slides

    def ensure_slide(self) -> None:
        """Pandoc fills in the template's list of slides, so there must be one."""
        presentation = self.read("ppt/presentation.xml")
        if presentation.find(f"{P}sldIdLst") is not None:
            return
        part = self.next_part("ppt/slides/slide")
        self.write(part, etree.fromstring(EMPTY_SLIDE))
        self.add_content_type(part, "slide")
        self.add_relationship(part, self.need_layout("Title and Content"), "slideLayout")
        identifier = self.add_relationship("ppt/presentation.xml", part, "slide")
        slides = etree.Element(f"{P}sldIdLst")
        entry = etree.SubElement(slides, f"{P}sldId")
        entry.set("id", "256")
        entry.set(f"{R}id", identifier)
        after = [f"{P}{tag}" for tag in ("sldMasterIdLst", "notesMasterIdLst", "handoutMasterIdLst")]
        last = [child for child in presentation if child.tag in after][-1]
        last.addnext(slides)
        self.write("ppt/presentation.xml", presentation)


def shape(layout: etree._Element, index: int) -> etree._Element:
    for candidate in layout.iter(f"{P}sp"):
        placeholder = candidate.find(f".//{P}ph")
        if placeholder is not None and placeholder.get("idx") == str(index):
            return candidate
    raise ValueError(f"no placeholder {index}")


def title_shape(layout: etree._Element) -> etree._Element:
    for candidate in layout.iter(f"{P}sp"):
        placeholder = candidate.find(f".//{P}ph")
        if placeholder is not None and placeholder.get("type") in ("title", "ctrTitle"):
            return candidate
    raise ValueError("no title placeholder")


def place(element: etree._Element, box: Box) -> None:
    properties = element.find(f"{P}spPr")
    transform = properties.find(f"{A}xfrm")
    if transform is None:
        transform = etree.Element(f"{A}xfrm")
        properties.insert(0, transform)
        etree.SubElement(transform, f"{A}off")
        etree.SubElement(transform, f"{A}ext")
    for tag, names, values in (("off", ("x", "y"), box[:2]), ("ext", ("cx", "cy"), box[2:])):
        for name, value in zip(names, values):
            transform.find(f"{A}{tag}").set(name, str(value * POINT))


def make_content(element: etree._Element, box: Optional[Box] = None) -> None:
    """Turn a text placeholder into one that can also hold pictures and tables."""
    element.find(f".//{P}ph").attrib.pop("type", None)
    name = element.find(f".//{P}cNvPr")
    name.set("name", name.get("name").replace("Text Placeholder", "Content Placeholder"))
    if box is not None:
        place(element, box)


def remove(layout: etree._Element, index: int) -> None:
    element = shape(layout, index)
    element.getparent().remove(element)


def set_type(element: etree._Element, kind: str) -> None:
    element.find(f".//{P}ph").set("type", kind)


def add_copy(layout: etree._Element, source: int, index: int, name: str, box: Box) -> etree._Element:
    original = shape(layout, source)
    element = copy.deepcopy(original)
    original.addnext(element)
    element.find(f".//{P}ph").set("idx", str(index))
    ids = [int(e.get("id")) for e in layout.iter(f"{P}cNvPr")]
    label = element.find(f".//{P}cNvPr")
    label.set("id", str(max(ids) + 1))
    label.set("name", name)
    for extension in label.findall(f"{A}extLst"):
        label.remove(extension)
    place(element, box)
    return element


def add_date(layout: etree._Element, source: int, box: Box) -> None:
    """Pandoc leaves an empty, invalid shape on a title slide with nowhere for a date.

    Leave room above for three lines, as pandoc puts two breaks before the author.
    """
    if not any(ph.get("type") == "dt" for ph in layout.iter(f"{P}ph")):
        set_type(add_copy(layout, source, 20, "Date Placeholder 20", box), "dt")


def copy_list_style(target: etree._Element, source: etree._Element) -> None:
    old = target.find(f".//{A}lstStyle")
    old.getparent().replace(old, copy.deepcopy(source.find(f".//{A}lstStyle")))


def bullet_levels(element: etree._Element, body_style: etree._Element) -> None:
    """Start bullets at the first level, using the master's own second-level style.

    These templates leave the first level unmarked, so a markdown list loses its
    bullets. Pandoc marks ordinary paragraphs as unbulleted, so they do not change.
    """
    styles = element.find(f".//{A}lstStyle")
    for level in range(1, 5):
        style = styles.find(f"{A}lvl{level}pPr")
        if style is None:
            style = etree.Element(f"{A}lvl{level}pPr")
            styles.insert(level - 1, style)
            etree.SubElement(style, f"{A}defRPr")
        master = body_style.find(f"{A}lvl{level + 1}pPr")
        for name in ("marL", "indent"):
            style.set(name, master.get(name))
        for old in [child for child in style if etree.QName(child).localname.startswith("bu")]:
            style.remove(old)
        spacing = [child for child in style if etree.QName(child).localname in ("lnSpc", "spcBef", "spcAft")]
        for offset, bullet in enumerate(c for c in master if etree.QName(c).localname.startswith("bu")):
            style.insert(len(spacing) + offset, copy.deepcopy(bullet))


# cambridge-reference.potx: 720 x 540 points. The title bar ends at 94 points.


def cambridge_title(layout: etree._Element) -> None:
    add_date(layout, 1, (30, 292, 659, 30))


def cambridge_section(layout: etree._Element) -> None:
    place(title_shape(layout), (30, 20, 660, 60))  # White text, so keep it on the bar.


def cambridge_content(layout: etree._Element) -> None:
    place(shape(layout, 1), (30, 134, 659, 320))


def cambridge_caption(layout: etree._Element) -> None:
    place(title_shape(layout), (30, 20, 660, 60))
    place(shape(layout, 1), (282, 134, 402, 320))
    place(shape(layout, 2), (36, 134, 237, 320))


def repair_cambridge(template: Template) -> None:
    template.drop_what_pandoc_loses()
    template.edit_layout("Title Slide", cambridge_title)
    template.edit_layout("Section Header", cambridge_section)
    template.edit_layout("Title and Content", cambridge_content)
    template.edit_layout("Content with Caption", cambridge_caption)
    template.ensure_slide()


# judge-exec-reference.potx: 720 x 540 points


def repair_judge(template: Template) -> None:
    template.drop_what_pandoc_loses()
    body_style = template.read("ppt/slideMasters/slideMaster1.xml").find(f".//{P}bodyStyle")

    def title(layout: etree._Element) -> None:
        set_type(title_shape(layout), "ctrTitle")
        remove(layout, 11)
        set_type(shape(layout, 10), "subTitle")
        place(shape(layout, 10), (22, 214, 621, 80))
        add_date(layout, 10, (22, 296, 621, 30))

    def section(layout: etree._Element) -> None:
        set_type(shape(layout, 14), "title")

    def two(layout: etree._Element) -> None:
        remove(layout, 18)
        for index in (14, 15):
            bullet_levels(shape(layout, index), body_style)

    def comparison(layout: etree._Element) -> None:
        remove(layout, 18)
        for content, heading, left in ((14, 19, 26), (15, 20, 367)):
            set_type(add_copy(layout, content, heading, f"Text Placeholder {heading}", (left, 103, 327, 40)), "body")
            place(shape(layout, content), (left, 150, 327, 307))
            bullet_levels(shape(layout, content), body_style)

    def caption(layout: etree._Element) -> None:
        remove(layout, 15)
        place(shape(layout, 14), (366, 103, 328, 354))
        bullet_levels(shape(layout, 16), body_style)

    template.edit_layout("Title and Content", lambda layout: bullet_levels(shape(layout, 1), body_style))
    template.add_layout("Title Slide - Grey", "Title Slide", title)
    template.add_layout("05_Divider", "Section Header", section)
    template.add_layout("06_Content: Two", "Two Content", two)
    template.add_layout("06_Content: Two", "Comparison", comparison)
    template.add_layout("11_Content: Two and Left Text", "Content with Caption", caption)
    template.add_layout("24_Empty", "Blank")
    template.ensure_slide()


# judge-exec-reference-2024.potx: 960 x 540 points


def judge_2024_title(layout: etree._Element) -> None:
    set_type(title_shape(layout), "ctrTitle")
    set_type(shape(layout, 1), "subTitle")
    place(shape(layout, 1), (74, 286, 456, 66))
    add_date(layout, 1, (74, 354, 456, 24))


def judge_2024_two(layout: etree._Element) -> None:
    make_content(shape(layout, 10), (38, 132, 437, 340))
    make_content(shape(layout, 12), (486, 132, 436, 340))


def judge_2024_caption(layout: etree._Element) -> None:
    place(shape(layout, 10), (38, 100, 437, 372))
    set_type(shape(layout, 10), "body")
    place(shape(layout, 12), (486, 100, 436, 372))
    remove(layout, 13)
    remove(layout, 14)


def repair_judge_2024(template: Template) -> None:
    template.drop_what_pandoc_loses()
    template.edit_layout("Title Slide", judge_2024_title)
    template.edit_layout("Two Content", judge_2024_two)
    template.edit_layout("Comparison", judge_2024_two)
    columns = template.read(template.need_layout("Two Content"))

    def content(layout: etree._Element) -> None:
        make_content(shape(layout, 10), (38, 99, 884, 370))
        copy_list_style(shape(layout, 10), shape(columns, 10))

    template.edit_layout("Title and Content", content)
    # The layout of this name is for breakout groups, with a clock where pandoc
    # would put the picture. Keep it under a name that says so.
    if template.layout("Breakout Groups") is None:
        template.edit_layout("Content with Caption", lambda layout: layout.find(f"{P}cSld").set("name", "Breakout Groups"))
    template.add_layout("Two Content", "Content with Caption", judge_2024_caption)


REPAIRS: Dict[str, Callable[[Template], None]] = {
    "cambridge-reference.potx": repair_cambridge,
    "judge-exec-reference.potx": repair_judge,
    "judge-exec-reference-2024.potx": repair_judge_2024,
}


def main() -> None:
    for name, repair in REPAIRS.items():
        template = Template(INCLUDES / name)
        repair(template)
        print(f"{name}: {'repaired' if template.save() else 'nothing to do'}")


if __name__ == "__main__":
    main()
