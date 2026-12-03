"""Save and restore the assistant's settings as one small JSON file.

  settings.py export OUT_FILE LCA_HOME   write profile + config files to OUT_FILE
  settings.py import IN_FILE LCA_HOME    write the saved config files back (old ones backed up)
  settings.py profile IN_FILE            print the saved profile name

The file holds your chosen profile and model plus the text of config/ and models/
(OpenCode config, mode prompts, Modelfiles), so any edits you made survive an
uninstall. It contains no model weights, sessions or credentials.
"""
import datetime
import json
import os
import platform
import sys

FORMAT = "local-coding-assistant-settings"
SAVED_DIRS = ("config", "models")


def read_env(path):
    values = {}
    if os.path.exists(path):
        for line in open(path, encoding="utf-8"):
            if "=" in line:
                k, v = line.strip().split("=", 1)
                values[k] = v
    return values


def export(out_file, home):
    profile = read_env(os.path.join(home, ".lca", "profile.env"))
    files = {}
    for d in SAVED_DIRS:
        for root, _, names in os.walk(os.path.join(home, d)):
            for n in sorted(names):
                full = os.path.join(root, n)
                rel = os.path.relpath(full, home).replace(os.sep, "/")
                files[rel] = open(full, encoding="utf-8").read()
    data = {
        "format": FORMAT,
        "version": 1,
        "saved_at": datetime.datetime.now().isoformat(timespec="seconds"),
        "saved_on": f"{platform.system()} {platform.machine()}",
        "profile": profile.get("LCA_PROFILE", "coder"),
        "model_tag": profile.get("LCA_MODEL_TAG", "lca-coder"),
        "opencode_version": "2.4.4",
        "files": files,
    }
    with open(out_file, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
    print(f"saved settings to {out_file} ({os.path.getsize(out_file) // 1024 + 1} KB)")


def load(in_file):
    data = json.load(open(in_file, encoding="utf-8"))
    if data.get("format") != FORMAT:
        sys.exit(f"{in_file} is not a local-coding-assistant settings file")
    return data


def do_import(in_file, home):
    data = load(in_file)
    stamp = datetime.datetime.now().strftime("%Y%m%d%H%M%S")
    for rel, text in data.get("files", {}).items():
        parts = rel.split("/")
        # Only ever write inside config/ or models/ of this repository.
        if parts[0] not in SAVED_DIRS or ".." in parts or os.path.isabs(rel):
            print(f"  skipped unsafe path {rel}")
            continue
        dest = os.path.join(home, *parts)
        if os.path.exists(dest):
            if open(dest, encoding="utf-8").read() == text:
                continue
            os.replace(dest, f"{dest}.bak.{stamp}")
            print(f"  restored {rel} (previous version kept as {rel}.bak.{stamp})")
        else:
            print(f"  restored {rel}")
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        with open(dest, "w", encoding="utf-8") as f:
            f.write(text)
    print(f"  profile from settings: {data.get('profile')}")


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    cmd = sys.argv[1]
    if cmd == "export" and len(sys.argv) == 4:
        export(sys.argv[2], sys.argv[3])
    elif cmd == "import" and len(sys.argv) == 4:
        do_import(sys.argv[2], sys.argv[3])
    elif cmd == "profile":
        print(load(sys.argv[2]).get("profile", "coder"))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
