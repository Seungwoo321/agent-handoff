"""Build deterministic, host-specific plugin ZIPs from an explicit allowlist."""
from hashlib import sha256
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo
import json

ROOT = Path(__file__).resolve().parent.parent
VERSION = json.loads((ROOT / "plugin.json").read_text())["version"]
common = [
    "README.md", "LICENSE", "pyproject.toml", "assets/icon.png",
    "docs/design.md", "docs/setup.md",
    "sql/001_handoff.sql", "sql/002_read_and_roles.sql",
    "src/agent_handoff/__init__.py", "src/agent_handoff/cli.py",
    "src/agent_handoff/settings.py", "src/agent_handoff/claude_mcp.py",
    "skills/work-handoff/SKILL.md", "skills/setup-handoff/SKILL.md",
]
formats = {
    "codex": ["plugin.json", ".agents/plugins/marketplace.json"],
    "claude": [".claude-plugin/plugin.json", ".claude-plugin/marketplace.json"],
}
out = ROOT / "dist"
out.mkdir(exist_ok=True)
sums = []
for label, extra in formats.items():
    dest = out / f"agent-handoff-{VERSION}-{label}.zip"
    with ZipFile(dest, "w", ZIP_DEFLATED) as archive:
        for relative in sorted(common + extra):
            item = ROOT / relative
            if not item.is_file() or item.is_symlink() or not item.resolve().is_relative_to(ROOT):
                raise SystemExit(f"Unsafe archive input: {relative}")
            info = ZipInfo(relative)
            info.compress_type = ZIP_DEFLATED
            info.external_attr = 0o100644 << 16
            archive.writestr(info, item.read_bytes())
    with ZipFile(dest) as archive:
        assert archive.testzip() is None
        assert set(archive.namelist()) == set(common + extra)
    sums.append(f"{sha256(dest.read_bytes()).hexdigest()}  {dest.name}")
(out / "SHA256SUMS").write_text("\n".join(sums) + "\n", encoding="ascii")
print("\n".join(sums))
