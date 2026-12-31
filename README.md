# shaula-grub-theme

Just a custom GRUB2 theme I put together for myself based on what I like. Nothing special.

## Screens

| Linux | LTS | Windows | UEFI / BIOS |
|---|---|---|---|
| ![Linux](assets/previews/shaula/preview-01-linux.png) | ![LTS](assets/previews/shaula/preview-02-lts.png) | ![Windows](assets/previews/shaula/preview-03-windows.png) | ![UEFI / BIOS](assets/previews/shaula/preview-04-uefi.png) |

## Usage

Requires GRUB2 (`gfxterm`) and Python with `Pillow` and `numpy`.

```bash
git clone https://github.com/nuocmatParis/shaula-grub-theme.git
cd shaula-grub-theme
sudo ./install.sh
```

You can change the palette (`shaula_warm`, `monitoring_blue`, `monochrome`) or revert anytime:

```bash
sudo ./install.sh --palette monitoring_blue
sudo ./install.sh --uninstall
```

## Credits

Idea and layout inspired by [Miku-Dating-Sim-GRUB-Theme](https://github.com/Thang1191/Miku-Dating-Sim-GRUB-Theme) and Matrix Morpheus GRUB Theme.
