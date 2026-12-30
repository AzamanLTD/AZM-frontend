"""Check Android's final compiled backup policy, including renamed XML resources."""
import argparse
import re
import subprocess
from xml.etree import ElementTree as ET


DOMAINS = {
    "root", "file", "database", "sharedpref", "external",
    "device_root", "device_file", "device_database", "device_sharedpref",
}


def xml_tree(dump):
    """Read element hierarchy and the few literal values used in backup rules."""
    root = ET.Element("dump")
    stack = [(-1, root)]
    for line in dump.splitlines():
        token = re.match(r"^( *)(E|A): (.+)", line)
        if not token:
            continue
        padding, kind, content = token.groups()
        indent = len(padding)
        while stack[-1][0] >= indent:
            stack.pop()
        parent = stack[-1][1]
        if kind == "E":
            stack.append((indent, ET.SubElement(parent, content.split()[0])))
        else:
            key, _, value = content.partition("=")
            key = key.removeprefix("http://schemas.android.com/apk/res/android:")
            key = key.split("(")[0]
            parent.set(key, value.split(" (Raw:")[0].strip('"'))
    return root


def verify(manifest, resources, read_rules):
    apps = xml_tree(manifest).findall("manifest/application")
    if len(apps) != 1 or apps[0].get("allowBackup") != "false":
        raise ValueError("Compiled application must explicitly disable backup")
    ref = apps[0].get("dataExtractionRules", "")
    if not re.fullmatch(r"@0x[0-9a-fA-F]+", ref):
        raise ValueError("Compiled application has no extraction rules reference")
    # Shrinking can turn res/xml/data_extraction_rules.xml into e.g. res/4j.xml.
    # Follow the actual manifest resource ID, never an assumed filename.
    sections = re.split(r"(?m)^\s*resource\s+", resources)
    matches = [s for s in sections if s.startswith(ref[1:] + " ")]
    if len(matches) != 1:
        raise ValueError("Cannot resolve the compiled extraction rules")
    paths = re.findall(r"(?m)^\s*\([^)]*\)\s+\(file\)\s+(res/\S+\.xml)\b", matches[0])
    if not paths or not re.search(r"(?m)^\s*\(\)\s+\(file\)", matches[0]):
        raise ValueError("Missing default extraction rules")
    for path in set(paths):
        roots = xml_tree(read_rules(path)).findall("data-extraction-rules")
        if len(roots) != 1:
            raise ValueError("Invalid data extraction policy")
        for mode in ("cloud-backup", "device-transfer"):
            sections = roots[0].findall(mode)
            if len(sections) != 1 or sections[0].find(".//include") is not None:
                raise ValueError(f"Invalid {mode} policy")
            excluded = {node.get("domain") for node in sections[0].findall("exclude")
                        if node.get("path") == "."}
            if excluded != DOMAINS:
                raise ValueError(f"Incomplete {mode} exclusions")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("aapt2")
    parser.add_argument("apk")
    args = parser.parse_args()

    def dump(kind, *params):
        return subprocess.check_output([args.aapt2, "dump", kind, args.apk, *params],
                                       encoding="utf-8", errors="replace", timeout=60)

    def xml(path):
        return dump("xmltree", "--file", path)

    verify(xml("AndroidManifest.xml"), dump("resources"), xml)
    print("Both compiled backup paths exclude all nine local storage domains.")


if __name__ == "__main__":
    main()
