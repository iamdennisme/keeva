"""Render installer branding from design tokens and the source product mark."""
from glob import glob
from pathlib import Path

from PIL import Image, ImageColor, ImageDraw, ImageFilter, ImageFont, ImageOps

from .spec import InstallerSpec, assert_no_forbidden_ui_terms

TITLEBAR_HEIGHT_PT = 28


def _rgba(color: str, alpha: float = 1.0) -> tuple[int, int, int, int]:
    return (*ImageColor.getrgb(color)[:3], round(255 * alpha))


def _gradient(size: tuple[int, int], start: tuple[int, int, int, int], end: tuple[int, int, int, int]) -> Image.Image:
    image = Image.new('RGBA', size)
    draw = ImageDraw.Draw(image)
    height = max(1, size[1] - 1)
    for y in range(size[1]):
        fraction = y / height
        color = tuple(round(a + (b - a) * fraction) for a, b in zip(start, end))
        draw.line((0, y, size[0], y), fill=color)
    return image


def _radial_orb(size: tuple[int, int], center: tuple[float, float], radius: float, color: tuple[int, int, int, int]) -> Image.Image:
    layer = Image.new('RGBA', size)
    draw = ImageDraw.Draw(layer)
    cx, cy = center
    draw.ellipse((cx - radius, cy - radius, cx + radius, cy + radius), fill=color)
    return layer.filter(ImageFilter.GaussianBlur(radius * 0.48))


def _load_cjk_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = [
        *sorted(glob('/System/Library/AssetsV2/com_apple_MobileAsset_Font*/*/AssetData/PingFang.ttc')),
        '/System/Library/Fonts/PingFang.ttc',
        '/System/Library/Fonts/STHeiti Medium.ttc',
        '/System/Library/Fonts/Hiragino Sans GB.ttc',
        '/usr/share/fonts/opentype/noto/NotoSansCJK-Medium.ttc',
        '/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc',
        'C:/Windows/Fonts/msyh.ttc',
    ]
    for path in candidates:
        if Path(path).is_file():
            try:
                return ImageFont.truetype(path, size=size)
            except OSError:
                continue
    return ImageFont.load_default()


def generate_macos_dmg_background(out_dir: Path, spec: InstallerSpec) -> dict[str, Path]:
    """Render Direction A (cool-neutral studio canvas) at 1x and 2x for Keeva.dmg."""
    hint = spec.copy['macos_dmg_hint']
    assert_no_forbidden_ui_terms(hint, spec)
    out_dir.mkdir(parents=True, exist_ok=True)
    width_pt = spec.macos.dmg_window_width
    height_pt = spec.macos.dmg_window_height - TITLEBAR_HEIGHT_PT
    scale = 2
    size_2x = (width_pt * scale, height_pt * scale)

    canvas = _gradient(size_2x, _rgba('#dfe3eb'), _rgba('#d3d8e3'))
    canvas = Image.alpha_composite(
        canvas,
        _radial_orb(size_2x, (80 * scale, 80 * scale), 150 * scale, _rgba('#195ddd', 0.065)),
    )
    canvas = Image.alpha_composite(
        canvas,
        _radial_orb(size_2x, ((width_pt - 90) * scale, (height_pt - 60) * scale), 150 * scale, _rgba('#00857c', 0.06)),
    )

    slot_size = 152 * scale
    slot_radius = 26 * scale
    overlay = Image.new('RGBA', size_2x)
    draw = ImageDraw.Draw(overlay)
    for cx_pt, cy_pt in (
        (spec.macos.dmg_app_x, spec.macos.dmg_app_y),
        (spec.macos.dmg_apps_x, spec.macos.dmg_apps_y),
    ):
        left = round(cx_pt * scale - slot_size / 2)
        top = round(cy_pt * scale - slot_size / 2)
        draw.rounded_rectangle(
            (left, top, left + slot_size, top + slot_size),
            radius=slot_radius,
            fill=_rgba('#ffffff', 0.28),
            outline=_rgba('#ffffff', 0.56),
            width=scale,
        )

    # Centered restrained arrow between Keeva.app and Applications.
    mid_x = ((spec.macos.dmg_app_x + spec.macos.dmg_apps_x) / 2) * scale
    mid_y = ((spec.macos.dmg_app_y + spec.macos.dmg_apps_y) / 2) * scale
    half_len = 21 * scale
    head = 6.5 * scale
    arrow_color = _rgba('#4f5869', 0.72)
    draw.line(
        (mid_x - half_len, mid_y, mid_x + half_len, mid_y),
        fill=arrow_color,
        width=round(1.8 * scale),
    )
    draw.line(
        (mid_x + half_len - head, mid_y - head, mid_x + half_len, mid_y),
        fill=arrow_color,
        width=round(1.8 * scale),
    )
    draw.line(
        (mid_x + half_len - head, mid_y + head, mid_x + half_len, mid_y),
        fill=arrow_color,
        width=round(1.8 * scale),
    )

    font = _load_cjk_font(13 * scale)
    bbox = draw.textbbox((0, 0), hint, font=font)
    text_w = bbox[2] - bbox[0]
    text_h = bbox[3] - bbox[1]
    text_x = (size_2x[0] - text_w) / 2 - bbox[0]
    text_y = (height_pt - 36) * scale - text_h / 2 - bbox[1]
    draw.text((text_x, text_y), hint, fill=_rgba('#3a4252', 1.0), font=font)

    final_2x = Image.alpha_composite(canvas, overlay).convert('RGB')
    final_1x = final_2x.resize((width_pt, height_pt), Image.Resampling.LANCZOS)

    path_1x = out_dir / 'dmg-background.png'
    path_2x = out_dir / 'dmg-background@2x.png'
    final_1x.save(path_1x, format='PNG')
    final_2x.save(path_2x, format='PNG')
    return {
        'dmg-background.png': path_1x,
        'dmg-background@2x.png': path_2x,
    }


def generate_linux_icons(out_dir: Path, spec: InstallerSpec) -> dict[str, Path]:
    """Generate hicolor PNG icons for Linux desktop integration."""
    out_dir.mkdir(parents=True, exist_ok=True)
    outputs = {}
    with Image.open(spec.repo_root / 'design/keeva-mark.png') as source:
        mark = source.convert('RGBA')
    for size in (16, 32, 48, 64, 128, 256, 512):
        path = out_dir / f'{size}x{size}.png'
        icon = ImageOps.contain(mark, (size, size), Image.Resampling.LANCZOS)
        canvas = Image.new('RGBA', (size, size), (0, 0, 0, 0))
        canvas.alpha_composite(icon, ((size - icon.width) // 2, (size - icon.height) // 2))
        canvas.save(path, format='PNG')
        outputs[str(size)] = path
    return outputs
