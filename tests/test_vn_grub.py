#!/usr/bin/env python3
"""Sanity tests for vn-grub entry resolution, layout scaling, Bayer dither, and grub.cfg parsing."""

from __future__ import annotations

import importlib.machinery
import importlib.util
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

REPO_DIR = Path(__file__).resolve().parent.parent


def load_vn_grub():
    loader = importlib.machinery.SourceFileLoader("vn_grub_mod", str(REPO_DIR / "vn-grub"))
    spec = importlib.util.spec_from_loader("vn_grub_mod", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def test_class_resolution():
    mod = load_vn_grub()
    _, pack = mod.load_pack("shaula")
    assert mod.resolve_state_for_entry({"title": "CachyOS Linux", "classes": ["cachyos", "gnu-linux"]}, pack) == "linux"
    assert mod.resolve_state_for_entry({"title": "Ubuntu", "classes": ["ubuntu", "gnu-linux"]}, pack) == "linux"
    assert mod.resolve_state_for_entry({"title": "Fedora Linux", "classes": ["fedora", "gnu-linux"]}, pack) == "linux"
    assert mod.resolve_state_for_entry({"title": "CachyOS Linux (LTS)", "classes": ["cachyos-lts", "cachyos"]}, pack) == "lts"
    assert mod.resolve_state_for_entry({"title": "Windows 11", "classes": ["windows11", "windows", "os"]}, pack) == "windows"
    assert mod.resolve_state_for_entry({"title": "UEFI / BIOS Settings", "classes": ["efi"]}, pack) == "uefi"
    assert mod.resolve_state_for_entry({"title": "Arch Linux LTS", "classes": ["gnu-linux"]}, pack) == "lts"
    assert mod.resolve_state_for_entry({"title": "Windows Boot Manager", "classes": ["os"]}, pack) == "windows"


def test_responsive_layouts():
    mod = load_vn_grub()
    for w, h in ((1920, 1080), (2560, 1440), (2560, 1600), (3840, 2160)):
        lay = mod.compute_layout(w, h, 4)
        dx1, dy1, dx2, dy2 = lay["dlg_box"]
        mx1, my1, mx2, my2 = lay["menu_box"]
        px1, py1, px2, py2 = lay["pbar_box"]
        assert 0 < dx1 < dx2 < mx1 < mx2 < w
        assert 0 < my1 <= dy1 < dy2 < py1 < py2 < h
        assert dy2 == my2
        assert px1 == dx1 and px2 == mx2


def test_dating_sim_palettes_and_dither():
    mod = load_vn_grub()
    for pal_name in ("shaula_warm", "monitoring_blue", "monochrome"):
        assert pal_name in mod.DATING_SIM_PALETTES
    sample_bg = Image.new("RGB", (128, 80), (128, 128, 128))
    dithered = mod.bayer_dither_bg(sample_bg, 64, 40, (44, 28, 36), (252, 248, 244))
    assert dithered.size == (64, 40)
    colors = {tuple(int(c) for c in px) for px in np.asarray(dithered).reshape(-1, 3)}
    assert colors <= {(44, 28, 36), (252, 248, 244)}


def test_resolution_override():
    mod = load_vn_grub()
    assert mod.detect_resolution("1920x1080") == (1920, 1080)
    assert mod.detect_resolution("2560x1600") == (2560, 1600)


def test_parse_grub_cfg():
    mod = load_vn_grub()
    sample = """
menuentry 'Ubuntu' --class ubuntu --class gnu-linux {
  linux /boot/vmlinuz
}
submenu 'Advanced options for Ubuntu' {
  menuentry 'Ubuntu recovery' --class recovery {
  }
}
menuentry "Windows Boot Manager" --class windows --class os {
  chainloader /EFI/Microsoft/Boot/bootmgfw.efi
}
if [ "$grub_platform" = "efi" ]; then
  menuentry 'UEFI Firmware Settings' --class efi {
    fwsetup
  }
fi
"""
    with tempfile.TemporaryDirectory() as td:
        cfg = Path(td) / "grub.cfg"
        cfg.write_text(sample, encoding="utf-8")
        entries = mod.parse_grub_cfg(cfg)
        assert len(entries) == 3
        assert entries[0] == {"title": "Ubuntu", "classes": ["ubuntu", "gnu-linux"]}
        assert entries[1] == {"title": "Windows Boot Manager", "classes": ["windows", "os"]}
        assert entries[2] == {"title": "UEFI Firmware Settings", "classes": ["efi"]}


def test_theme_txt_grub2_syntax():
    import argparse
    import re
    mod = load_vn_grub()
    valid_global = {
        "title-text", "desktop-image", "desktop-color", "terminal-font",
        "terminal-left", "terminal-top", "terminal-width", "terminal-height", "terminal-border",
    }
    valid_props = {
        "id", "left", "top", "width", "height", "align", "color", "font", "text",
        "item_font", "selected_item_font", "item_height", "item_spacing", "item_padding",
        "icon_width", "icon_height", "item_icon_space", "item_color", "selected_item_color",
        "scrollbar", "bar_style", "highlight_style", "highlight_overlay",
        "fg_color", "bg_color", "border_color",
    }
    with tempfile.TemporaryDirectory() as td:
        out_dir = Path(td) / "theme"
        args = argparse.Namespace(
            pack="shaula", palette="shaula_warm", bg=None, res="2560x1600", lang="en",
            grub_cfg=None, entries_json=None, fast=False, out=str(out_dir), preview_mode=False,
        )
        mod.build_theme(args)
        assert (out_dir / "background.png").is_file()
        assert (out_dir / "theme.txt").is_file()
        in_block = False
        for raw in (out_dir / "theme.txt").read_text(encoding="utf-8").splitlines():
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            if line.startswith("+ ") and line.endswith("{"):
                in_block = True
                continue
            if line == "}":
                in_block = False
                continue
            if not in_block:
                # GRUB2 global properties MUST be quoted strings: key: "value"
                m = re.match(r'^([a-z0-9-]+):\s+"([^"]*)"$', line)
                assert m, f"Invalid global GRUB2 theme.txt line (must be quoted string): {line}"
                assert m.group(1) in valid_global, f"Unknown global key: {m.group(1)}"
            else:
                m = re.match(r"^([a-z0-9_]+)\s*=\s*(.+)$", line)
                assert m, f"Invalid component property line: {line}"
                assert m.group(1) in valid_props, f"Unknown GRUB2 property: {m.group(1)}"


if __name__ == "__main__":
    test_class_resolution()
    test_responsive_layouts()
    test_dating_sim_palettes_and_dither()
    test_resolution_override()
    test_parse_grub_cfg()
    test_theme_txt_grub2_syntax()
    print("All vn-grub tests passed!")
