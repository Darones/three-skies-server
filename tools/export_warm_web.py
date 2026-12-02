"""Build a QA web export whose main scene is the WarmScheduler probe.

Not a release tool. The real export stays tools/web_export.py; this one only
exists so the progressive warm can be measured in the browser (the browser is
where shader linking is synchronous). project.godot is always restored and the
temporary qa_web/ folder is always removed.

    python tools/export_warm_web.py
    python -m http.server 8081 --directory build/web-warm
    node tools/freeze_web_cdp.mjs --url "http://127.0.0.1:8081/?mode=tutorial&lobby=60&run=90" ...
"""

from __future__ import annotations

import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "project.godot"
QA_DIR = ROOT / "qa_web"
OUT = ROOT / "build" / "web-warm"
PROBE_SCRIPT = ROOT / "tools" / "warm_scheduler_probe.gd"


def replace_line(text: str, prefix: str, value: str) -> str:
    lines = text.splitlines()
    for index, line in enumerate(lines):
        if line.startswith(prefix):
            lines[index] = f"{prefix}{value}"
            return "\n".join(lines) + "\n"
    raise SystemExit(f"line {prefix!r} not found")


def main() -> None:
    backup_project = PROJECT.with_suffix(".godot.warm_backup")
    shutil.copy2(PROJECT, backup_project)
    try:
        if QA_DIR.exists():
            shutil.rmtree(QA_DIR)
        QA_DIR.mkdir()
        shutil.copy2(PROBE_SCRIPT, QA_DIR / "warm_scheduler_probe.gd")
        (QA_DIR / "WarmSchedulerProbe.tscn").write_text(
            '[gd_scene format=3]\n\n'
            '[ext_resource type="Script" path="res://qa_web/warm_scheduler_probe.gd" id="1"]\n\n'
            '[node name="WarmSchedulerProbe" type="Node"]\n'
            'script = ExtResource("1")\n',
            encoding="utf-8",
            newline="",
        )

        project = PROJECT.read_text(encoding="utf-8")
        project = replace_line(project, 'run/main_scene="', "res://qa_web/WarmSchedulerProbe.tscn" + '"')
        project = project.replace(
            'renderer/rendering_method="forward_plus"',
            'renderer/rendering_method="gl_compatibility"',
        )
        project = project.replace(
            'renderer/rendering_method.mobile="forward_plus"',
            'renderer/rendering_method.mobile="gl_compatibility"',
        )
        PROJECT.write_text(project, encoding="utf-8", newline="")

        # The qa_web files are new; let the editor scan them into the resource
        # database before the exporter builds the PCK.
        scan = subprocess.run(
            ["godot_console", "--headless", "--path", str(ROOT), "--editor", "--quit"],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=600,
        )
        print("SCAN_EXIT", scan.returncode)

        OUT.mkdir(parents=True, exist_ok=True)
        for old in OUT.iterdir():
            if old.is_file():
                old.unlink()
        result = subprocess.run(
            [
                "godot_console",
                "--headless",
                "--path",
                str(ROOT),
                "--export-release",
                "Web Standalone",
                str(OUT / "index.html"),
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=1800,
        )
        print("EXPORT_EXIT", result.returncode)
        print(result.stdout[-4000:])
        print(result.stderr[-4000:])
        if result.returncode != 0:
            raise SystemExit(result.returncode)
    finally:
        shutil.copy2(backup_project, PROJECT)
        backup_project.unlink()
        if QA_DIR.exists():
            shutil.rmtree(QA_DIR)
        print("RESTORED project.godot, removed qa_web/")
    print("QA_BUILD", OUT)


if __name__ == "__main__":
    main()
