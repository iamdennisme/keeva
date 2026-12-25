"""Render installer branding from design tokens and the source product mark."""
from glob import glob
from html import escape
import json
from pathlib import Path
import re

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


def _inline_keeva_mark_svg(spec: InstallerSpec, prefix: str) -> str:
    raw = (spec.repo_root / 'design/keeva_icon.svg').read_text(encoding='utf-8')
    # Strip comments and clip to concentric macOS/Win11 squircle with dark-mode rim.
    body = re.sub(r'<!--.*?-->', '', raw, flags=re.S)
    body = re.sub(
        r'<svg[^>]*>',
        '<svg width="60" height="60" viewBox="0 0 1024 1024" xmlns="http://www.w3.org/2000/svg" role="img" aria-label="Keeva">',
        body,
        count=1,
    )
    body = body.replace(
        '<defs>',
        '<defs><clipPath id="keeva-mark-clip"><rect x="0" y="0" width="1024" height="1024" rx="224" ry="224"/></clipPath>',
        1,
    )
    body = body.replace(
        '<rect width="1024" height="1024" fill="url(#bg)"/>',
        '<g clip-path="url(#keeva-mark-clip)"><rect width="1024" height="1024" fill="url(#bg)"/>',
        1,
    )
    body = body.replace(
        '</svg>',
        '<rect class="icon-rim" x="8" y="8" width="1008" height="1008" rx="216" ry="216" fill="none" stroke="#FFFFFF" stroke-width="16"/></g></svg>',
        1,
    )
    body = re.sub(r'\bid="([^"]+)"', lambda m: f'id="{prefix}-{m.group(1)}"', body)
    body = re.sub(r'url\(#([^)]+)\)', lambda m: f'url(#{prefix}-{m.group(1)})', body)
    return body.strip()


def generate_windows_installer_ui(out_dir: Path, spec: InstallerSpec) -> dict[str, Path]:
    """Generate the self-contained 380x276 WebView2 installer UI from tokens and spec copy."""
    tokens = json.loads((spec.repo_root / 'design/tokens.json').read_text(encoding='utf-8'))
    light = tokens['colors']['light']
    dark = tokens['colors']['dark']
    for value in spec.copy.values():
        assert_no_forbidden_ui_terms(value, spec)
    out_dir.mkdir(parents=True, exist_ok=True)
    mark_svgs = [_inline_keeva_mark_svg(spec, f'km{i}') for i in range(6)]
    c = spec.copy
    width = spec.windows.window_width
    height = spec.windows.window_height
    version_label = f'v{spec.version_short}'

    html = f'''<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>{escape(c['install_title'])}</title>
<style>
:root {{
  --surface: {light['surface']};
  --container: {light['container']};
  --container-high: {light['container-high']};
  --hover: {light['hover']};
  --text: {light['on-surface']};
  --muted: {light['on-surface-variant']};
  --outline: {light['outline']};
  --primary-grad: linear-gradient(180deg, #1f63e0 0%, #1855c9 100%);
  --primary-shadow: 0 2px 6px -1px rgba(20,28,43,0.18), 0 1px 2px rgba(20,28,43,0.08), inset 0 1px 0 rgba(255,255,255,0.18);
  --on-primary: {light['on-primary']};
  --progress-fill: {light['primary']};
  --switch-on: {light['primary']};
  --teal-c: {light['teal-c']};
  --on-teal-c: {light['on-teal-c']};
  --error-grad: linear-gradient(180deg, #c23548 0%, #a62537 100%);
  --error-shadow: 0 2px 6px -1px rgba(20,28,43,0.18), inset 0 1px 0 rgba(255,255,255,0.16);
  --on-error: {light['on-error']};
  --wash: radial-gradient(ellipse 90% 55% at 50% -15%, rgba(25,93,221,0.035) 0%, rgba(245,246,248,0.35) 55%, rgba(255,255,255,0) 100%);
  --track-idle: rgba(22,24,29,0.14);
  --close-hover-bg: rgba(22,24,29,0.06);
  --close-hover-fg: {light['on-surface']};
  --seg-active: {light['surface']};
  --seg-shadow: 0 1px 3px rgba(20,28,43,0.1), 0 0.5px 1px rgba(20,28,43,0.06);
  --icon-shadow: drop-shadow(0 6px 14px rgba(10,14,22,0.22));
  --icon-rim-opacity: 0.10;
}}
@media (prefers-color-scheme: dark) {{
  :root {{
    --surface: {dark['surface']};
    --container: {dark['container']};
    --container-high: {dark['container-high']};
    --hover: {dark['hover']};
    --text: {dark['on-surface']};
    --muted: {dark['on-surface-variant']};
    --outline: {dark['outline']};
    --primary-grad: linear-gradient(180deg, #2b6be8 0%, #1f5ad1 100%);
    --primary-shadow: 0 2px 8px rgba(0,0,0,0.42), inset 0 1px 0 rgba(255,255,255,0.16);
    --on-primary: #ffffff;
    --progress-fill: #4c8bf5;
    --switch-on: #2b6be8;
    --teal-c: {dark['teal-c']};
    --on-teal-c: {dark['on-teal-c']};
    --error-grad: linear-gradient(180deg, #c9384c 0%, #ad283b 100%);
    --error-shadow: 0 2px 8px rgba(0,0,0,0.42), inset 0 1px 0 rgba(255,255,255,0.14);
    --on-error: #ffffff;
    --wash: radial-gradient(ellipse 90% 55% at 50% -15%, rgba(76,139,245,0.055) 0%, rgba(17,19,23,0.25) 55%, rgba(24,26,32,0) 100%);
    --track-idle: rgba(240,242,247,0.16);
    --close-hover-bg: rgba(255,255,255,0.08);
    --close-hover-fg: {dark['on-surface']};
    --seg-active: {dark['container-high']};
    --seg-shadow: 0 1px 4px rgba(0,0,0,0.48);
    --icon-shadow: drop-shadow(0 8px 18px rgba(0,0,0,0.55));
    --icon-rim-opacity: 0.20;
  }}
}}
* {{ box-sizing: border-box; -webkit-user-select: none; user-select: none; }}
html, body {{
  margin: 0;
  padding: 0;
  width: 100%;
  background: var(--surface);
  color: var(--text);
  font-family: "MiSans", "Segoe UI Variable Text", "Microsoft YaHei UI", "Segoe UI", sans-serif;
  overflow: hidden;
}}
.hidden {{ display: none !important; }}
.shell {{ position: relative; width: 100%; min-height: {height}px; overflow: hidden; }}
.ambient {{ position: absolute; inset: 0 0 auto 0; height: 180px; background: var(--wash); pointer-events: none; }}
.drag-region {{ position: absolute; inset: 0 44px auto 0; height: 40px; z-index: 15; }}
.close-btn {{
  position: absolute; top: 10px; right: 10px; width: 28px; height: 28px; border: 0; border-radius: 7px;
  background: transparent; color: var(--muted); display: inline-flex; align-items: center; justify-content: center;
  cursor: pointer; z-index: 20; transition: background-color 120ms ease, color 120ms ease;
}}
.close-btn:hover {{ background: var(--close-hover-bg); color: var(--close-hover-fg); }}
.body {{
  position: relative; z-index: 10; min-height: {height}px; padding: 34px 28px 30px;
  display: flex; flex-direction: column; justify-content: center; align-items: center; text-align: center;
}}
.panel {{ display: flex; flex-direction: column; align-items: center; text-align: center; width: 100%; }}
.mark {{ line-height: 0; filter: var(--icon-shadow); }}
.icon-rim {{ stroke-opacity: var(--icon-rim-opacity); }}
h1 {{ margin: 14px 0 0; font-size: 20px; line-height: 26px; font-weight: 600; letter-spacing: -0.02em; color: var(--text); }}
.version {{ margin: 4px 0 0; font-size: 12px; line-height: 16px; color: var(--muted); font-variant-numeric: tabular-nums; }}
.subtitle {{ margin: 6px 0 0; font-size: 12px; line-height: 18px; color: var(--muted); }}
.actions {{ margin-top: 26px; display: flex; align-items: center; justify-content: center; gap: 10px; }}
.btn-primary, .btn-danger, .btn-secondary {{
  height: 38px; border-radius: 9999px; font-size: 14px; font-family: inherit; cursor: pointer;
  display: inline-flex; align-items: center; justify-content: center; gap: 6px;
  transition: transform 140ms ease, filter 140ms ease, background-color 120ms ease;
}}
.btn-primary {{
  border: 0; min-width: 156px; padding: 0 22px; font-weight: 500;
  background: var(--primary-grad); color: var(--on-primary); box-shadow: var(--primary-shadow);
}}
.btn-primary:hover, .btn-danger:hover {{ filter: brightness(1.06); }}
.btn-primary:active, .btn-danger:active, .btn-secondary:active {{ transform: scale(0.985); }}
.btn-danger {{
  border: 0; min-width: 108px; padding: 0 22px; font-weight: 500;
  background: var(--error-grad); color: var(--on-error); box-shadow: var(--error-shadow);
}}
.btn-secondary {{
  border: 1px solid var(--outline); min-width: 96px; padding: 0 20px; font-weight: 400;
  background: var(--container); color: var(--text);
}}
.btn-secondary:hover {{ background: var(--hover); }}
.btn-wide {{ width: 156px; margin-top: 24px; }}
.toggle-options {{
  margin-top: 12px; border: 0; background: transparent; color: var(--muted); font-size: 12px;
  line-height: 16px; padding: 2px 2px 2px 8px; display: inline-flex; align-items: center; gap: 4px; cursor: pointer;
  font-family: inherit;
}}
.toggle-options:hover {{ color: var(--text); }}
.chevron {{ transition: transform 200ms ease; }}
.chevron.open {{ transform: rotate(180deg); }}
.options-wrap {{ width: 100%; margin-top: 14px; text-align: left; }}
.card {{ background: var(--container); border: 1px solid var(--outline); border-radius: 12px; padding: 12px; }}
.opt-group + .opt-group {{ margin-top: 12px; }}
.opt-label {{ font-size: 12px; font-weight: 500; color: var(--muted); margin-bottom: 6px; }}
.seg {{ background: var(--container-high); border-radius: 9px; padding: 2px; display: grid; grid-template-columns: 1fr 1fr; gap: 2px; }}
.seg button {{
  height: 28px; border: 0; border-radius: 7px; background: transparent; color: var(--muted);
  font-size: 12px; font-weight: 500; font-family: inherit; cursor: pointer;
  display: inline-flex; align-items: center; justify-content: center; gap: 4px;
}}
.seg button.active {{ background: var(--seg-active); color: var(--text); box-shadow: var(--seg-shadow); }}
.path-row {{ display: flex; align-items: center; gap: 8px; }}
.path-box {{
  flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap;
  border-radius: 8px; border: 1px solid var(--outline); background: var(--surface); color: var(--text);
  padding: 6px 10px; font-size: 12px; font-family: Consolas, monospace;
}}
.browse-btn {{
  height: 30px; padding: 0 10px; border-radius: 8px; border: 1px solid var(--outline);
  background: var(--surface); color: var(--text); font-size: 12px; font-weight: 500; cursor: pointer; font-family: inherit;
}}
.switch-row {{ display: flex; align-items: center; justify-content: space-between; gap: 12px; font-size: 12px; color: var(--text); }}
.switch {{
  width: 38px; height: 22px; border: 0; border-radius: 9999px; padding: 2px;
  background: var(--track-idle); display: inline-flex; align-items: center; cursor: pointer;
}}
.switch.on {{ background: var(--switch-on); }}
.switch-thumb {{
  width: 18px; height: 18px; border-radius: 9999px; background: #ffffff;
  box-shadow: 0 1px 3px rgba(0,0,0,0.22); transition: transform 160ms ease;
}}
.switch.on .switch-thumb {{ transform: translateX(16px); }}
.progress-box {{ margin-top: 26px; width: 100%; max-width: 276px; }}
.track {{ height: 4px; width: 100%; border-radius: 9999px; background: var(--container-high); overflow: hidden; }}
.fill {{ height: 100%; width: 0%; border-radius: 9999px; background: var(--progress-fill); transition: width 220ms ease; }}
.progress-meta {{ margin-top: 8px; display: flex; justify-content: space-between; font-size: 12px; color: var(--muted); }}
.progress-pct {{ color: var(--text); font-variant-numeric: tabular-nums; }}
.done-badge {{
  width: 52px; height: 52px; border-radius: 9999px; background: var(--teal-c); color: var(--on-teal-c);
  display: flex; align-items: center; justify-content: center;
}}
.error-msg {{ margin: 8px 0 0; font-size: 12px; line-height: 18px; color: var(--muted); max-width: 296px; }}
</style>
</head>
<body>
<div class="shell" data-width="{width}" data-height="{height}">
  <div class="ambient"></div>
  <div class="drag-region" id="dragRegion"></div>
  <button class="close-btn" id="closeBtn" type="button" aria-label="{escape(c['cancel_button'])}">
    <svg width="11" height="11" viewBox="0 0 12 12" fill="none"><path d="M2 2L10 10M10 2L2 10" stroke="currentColor" stroke-width="1.3" stroke-linecap="round"/></svg>
  </button>
  <main class="body" id="bodyRoot">
    <section id="panelInstall" class="panel">
      <div class="mark">{mark_svgs[0]}</div>
      <h1>{escape(c['install_title'])}</h1>
      <p class="version" id="installVersion">{escape(version_label)}</p>
      <button id="installBtn" class="btn-primary btn-wide" type="button">
        <svg id="shieldIcon" class="hidden" width="14" height="14" viewBox="0 0 16 16" fill="none"><path d="M8 1.5L13 3.5V7.6C13 10.7 10.9 13.4 8 14.5C5.1 13.4 3 10.7 3 7.6V3.5L8 1.5Z" stroke="currentColor" stroke-width="1.5" stroke-linejoin="round"/></svg>
        <span>{escape(c['install_button'])}</span>
      </button>
      <button id="toggleOptionsBtn" class="toggle-options" type="button">
        <span>{escape(c['custom_options_label'])}</span>
        <svg id="optionsChevron" class="chevron" width="12" height="12" viewBox="0 0 16 16" fill="none"><path d="M4 6L8 10L12 6" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></svg>
      </button>
      <div id="optionsWrap" class="options-wrap hidden">
        <div class="card">
          <div class="opt-group">
            <div class="opt-label">{escape(c['scope_label'])}</div>
            <div class="seg">
              <button id="scopeUserBtn" class="active" type="button">{escape(c['scope_user'])}</button>
              <button id="scopeAllBtn" type="button">{escape(c['scope_all'])}</button>
            </div>
          </div>
          <div class="opt-group">
            <div class="opt-label">{escape(c['location_label'])}</div>
            <div class="path-row">
              <div id="pathBox" class="path-box"></div>
              <button id="browseBtn" class="browse-btn" type="button">{escape(c['browse_button'])}</button>
            </div>
          </div>
          <div class="opt-group">
            <div class="switch-row">
              <span>{escape(c['shortcut_label'])}</span>
              <button id="shortcutSwitch" class="switch" type="button" role="switch" aria-checked="false"><span class="switch-thumb"></span></button>
            </div>
          </div>
        </div>
      </div>
    </section>

    <section id="panelUpgrade" class="panel hidden">
      <div class="mark">{mark_svgs[1]}</div>
      <h1>{escape(c['upgrade_title'])}</h1>
      <p class="version" id="upgradeVersion"></p>
      <button id="upgradeBtn" class="btn-primary btn-wide" type="button">{escape(c['upgrade_button'])}</button>
    </section>

    <section id="panelConflict" class="panel hidden">
      <div class="mark">{mark_svgs[2]}</div>
      <h1>{escape(c['conflict_title'])}</h1>
      <p class="subtitle">{escape(c['conflict_message'])}</p>
      <div class="actions">
        <button id="conflictCancelBtn" class="btn-secondary" type="button">{escape(c['cancel_button'])}</button>
        <button id="conflictContinueBtn" class="btn-primary" type="button">{escape(c['conflict_close_button'])}</button>
      </div>
    </section>

    <section id="panelProgress" class="panel hidden">
      <div class="mark">{mark_svgs[3]}</div>
      <h1 id="progressTitle">{escape(c['progress_install_title'])}</h1>
      <div class="progress-box">
        <div class="track"><div id="progressFill" class="fill"></div></div>
        <div class="progress-meta">
          <span id="progressStage"></span>
          <span id="progressPct" class="progress-pct">0%</span>
        </div>
      </div>
    </section>

    <section id="panelDone" class="panel hidden">
      <div class="done-badge">
        <svg width="26" height="26" viewBox="0 0 24 24" fill="none"><path d="M5.5 12.5L9.8 16.8L18.5 7.5" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/></svg>
      </div>
      <h1 id="doneTitle">{escape(c['done_title'])}</h1>
      <div class="actions">
        <button id="doneLaunchBtn" class="btn-primary" type="button">{escape(c['open_app_button'])}</button>
        <button id="doneFinishBtn" class="btn-primary hidden" type="button">{escape(c['finish_button'])}</button>
      </div>
    </section>

    <section id="panelUninstall" class="panel hidden">
      <div class="mark">{mark_svgs[4]}</div>
      <h1>{escape(c['uninstall_title'])}</h1>
      <p class="subtitle">{escape(c['uninstall_keep_vaults'])}</p>
      <div class="actions">
        <button id="uninstallCancelBtn" class="btn-secondary" type="button">{escape(c['cancel_button'])}</button>
        <button id="uninstallBtn" class="btn-danger" type="button">{escape(c['uninstall_button'])}</button>
      </div>
    </section>

    <section id="panelError" class="panel hidden">
      <div class="mark">{mark_svgs[5]}</div>
      <h1 id="errorTitle"></h1>
      <p id="errorMessage" class="error-msg"></p>
      <div class="actions">
        <button id="errorCloseBtn" class="btn-primary" type="button">{escape(c['finish_button'])}</button>
      </div>
    </section>
  </main>
</div>
<script>
(function () {{
  const COPY = {json.dumps(dict(c), ensure_ascii=False)};
  const BASE_HEIGHT = {height};
  let optionsOpen = false;
  let state = {{
    screen: 'install',
    version: {json.dumps(spec.version_short)},
    previousVersion: null,
    scope: 'currentUser',
    installDir: '',
    desktopShortcut: false,
    progress: 0,
    stage: '',
    doneKind: 'install',
    errorTitle: '',
    errorMessage: ''
  }};

  function send(msg) {{
    if (window.chrome && window.chrome.webview && window.chrome.webview.postMessage) {{
      window.chrome.webview.postMessage(JSON.stringify(msg));
    }}
  }}

  function requestResize() {{
    const nextHeight = Math.max(BASE_HEIGHT, Math.ceil(document.getElementById('bodyRoot').scrollHeight));
    send({{ type: 'resize', height: nextHeight }});
  }}

  function applyState(next) {{
    if (!next || typeof next !== 'object') return;
    state = Object.assign({{}}, state, next);
    const panels = {{
      install: 'panelInstall',
      upgrade: 'panelUpgrade',
      conflict: 'panelConflict',
      progress: 'panelProgress',
      done: 'panelDone',
      uninstall: 'panelUninstall',
      error: 'panelError'
    }};
    Object.keys(panels).forEach(function (k) {{
      document.getElementById(panels[k]).classList.toggle('hidden', k !== state.screen);
    }});
    document.getElementById('installVersion').textContent = 'v' + state.version;
    document.getElementById('upgradeVersion').textContent =
      (state.previousVersion ? 'v' + state.previousVersion + ' \u2192 ' : '') + 'v' + state.version;
    const isAll = state.scope === 'allUsers';
    document.getElementById('scopeUserBtn').classList.toggle('active', !isAll);
    document.getElementById('scopeAllBtn').classList.toggle('active', isAll);
    document.getElementById('shieldIcon').classList.toggle('hidden', !isAll);
    document.getElementById('pathBox').textContent = state.installDir || '';
    const sw = document.getElementById('shortcutSwitch');
    sw.classList.toggle('on', Boolean(state.desktopShortcut));
    sw.setAttribute('aria-checked', String(Boolean(state.desktopShortcut)));
    document.getElementById('progressTitle').textContent =
      state.doneKind === 'upgrade' ? COPY.progress_upgrade_title :
      state.doneKind === 'uninstall' ? COPY.progress_uninstall_title : COPY.progress_install_title;
    const pct = Math.max(0, Math.min(100, Math.round(state.progress || 0)));
    document.getElementById('progressFill').style.width = pct + '%';
    document.getElementById('progressPct').textContent = pct + '%';
    document.getElementById('progressStage').textContent = state.stage || '';
    const isUninstallDone = state.doneKind === 'uninstall';
    document.getElementById('doneTitle').textContent =
      state.doneKind === 'upgrade' ? COPY.upgrade_done_title :
      isUninstallDone ? COPY.uninstall_done_title : COPY.done_title;
    document.getElementById('doneLaunchBtn').classList.toggle('hidden', isUninstallDone);
    document.getElementById('doneFinishBtn').classList.toggle('hidden', !isUninstallDone);
    document.getElementById('errorTitle').textContent = state.errorTitle || '';
    document.getElementById('errorMessage').textContent = state.errorMessage || '';
    requestResize();
  }}

  if (window.chrome && window.chrome.webview && window.chrome.webview.addEventListener) {{
    window.chrome.webview.addEventListener('message', function (ev) {{
      try {{
        const data = typeof ev.data === 'string' ? JSON.parse(ev.data) : ev.data;
        if (data && data.type === 'state') applyState(data.state);
        if (data && data.type === 'folderPicked' && data.path) {{
          send({{ type: 'setDir', path: data.path }});
        }}
      }} catch (_) {{}}
    }});
  }}

  document.getElementById('dragRegion').addEventListener('mousedown', function (e) {{
    if (e.button === 0) send({{ type: 'drag' }});
  }});
  document.getElementById('closeBtn').addEventListener('click', function () {{ send({{ type: 'close' }}); }});
  document.getElementById('toggleOptionsBtn').addEventListener('click', function () {{
    optionsOpen = !optionsOpen;
    document.getElementById('optionsWrap').classList.toggle('hidden', !optionsOpen);
    document.getElementById('optionsChevron').classList.toggle('open', optionsOpen);
    requestResize();
  }});
  document.getElementById('scopeUserBtn').addEventListener('click', function () {{ send({{ type: 'setScope', scope: 'currentUser' }}); }});
  document.getElementById('scopeAllBtn').addEventListener('click', function () {{ send({{ type: 'setScope', scope: 'allUsers' }}); }});
  document.getElementById('browseBtn').addEventListener('click', function () {{ send({{ type: 'browse' }}); }});
  document.getElementById('shortcutSwitch').addEventListener('click', function () {{ send({{ type: 'setShortcut', enabled: !state.desktopShortcut }}); }});
  document.getElementById('installBtn').addEventListener('click', function () {{ send({{ type: 'startInstall' }}); }});
  document.getElementById('upgradeBtn').addEventListener('click', function () {{ send({{ type: 'startInstall' }}); }});
  document.getElementById('conflictCancelBtn').addEventListener('click', function () {{ send({{ type: 'close' }}); }});
  document.getElementById('conflictContinueBtn').addEventListener('click', function () {{ send({{ type: 'closeAndContinue' }}); }});
  document.getElementById('doneLaunchBtn').addEventListener('click', function () {{ send({{ type: 'launchAndClose' }}); }});
  document.getElementById('doneFinishBtn').addEventListener('click', function () {{ send({{ type: 'close' }}); }});
  document.getElementById('uninstallCancelBtn').addEventListener('click', function () {{ send({{ type: 'close' }}); }});
  document.getElementById('uninstallBtn').addEventListener('click', function () {{ send({{ type: 'startUninstall' }}); }});
  document.getElementById('errorCloseBtn').addEventListener('click', function () {{ send({{ type: 'close' }}); }});

  send({{ type: 'ready' }});
}})();
</script>
</body>
</html>
'''
    assert_no_forbidden_ui_terms(html.split('<script>', 1)[0], spec)
    lower = html.lower()
    if re.search(r'https?://', lower.replace('http://www.w3.org/2000/svg', '')):
        raise ValueError('Installer UI must not reference external network URLs')
    path = out_dir / 'installer.html'
    path.write_text(html, encoding='utf-8', newline='\n')
    return {'installer.html': path}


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
