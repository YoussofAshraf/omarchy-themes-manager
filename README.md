# Theme Picker & Installer for Omarchy

Pick, preview and install Omarchy themes from one panel in the bar, laid out like the Plugin Manager.

**Installed** lists every theme on the machine beside a details pane with its screenshot, palette, source and folder.

- **Apply** the selected theme with the Apply button or Enter. Selecting a theme only shows its details, so you can browse, remove or update without changing your desktop.
- **Live preview** (optional, press P): move through the list and each theme is applied on the fly. Press Enter to keep one, or Esc to go back to the theme you had. It switches off again when you close the panel.
- **Check for updates** on git-installed themes, then **update** them
- **Remove** themes you installed. Built-in themes and the active theme are protected, and removal asks you to press again.
- **Open** a theme's repository or folder

**Browse** is the community catalog from [omarchy.org/themes](https://omarchy.org/themes/) (about 480 themes) as a card grid with screenshots. Press Enter, or click Install, to install and apply a theme right in the panel.

When changing a theme needs admin rights (Omarchy's browser colour policy), Omarchy's own polkit prompt asks for your password and says that Theme Picker & Installer is asking. The plugin never sees the password.

| Key | Installed | Browse |
|---|---|---|
| `1` / `2` | switch tab | switch tab |
| `↑ ↓` / `j k` | select | move |
| `← →` / `h l` | | move |
| `Enter` | apply | install & apply |
| `P` | live preview on/off (off each time you open) | |
| `U` / `C` | update / check updates | |
| `Del` | remove (press twice) | |
| `S` / `M` | source / mode filter | sort |
| `A` / `O` | | availability / open repository |
| `/` | search | search |
| `Esc` | revert & close | close |

Left click the palette icon in the bar opens the panel, middle click opens Browse, and right click opens Omarchy's theme switcher.

![Theme Picker & Installer](preview.png)

## Install

```bash
omarchy plugin add https://github.com/YoussofAshraf/omarchy-theme-manager
omarchy bar put io.github.youssofashraf.theme-manager --section right
```

## Remove

```bash
omarchy plugin remove io.github.youssofashraf.theme-manager
```

Removing the plugin leaves all your themes untouched.

## How it works

Everything goes through Omarchy's own commands, so the plugin behaves exactly like the menus do:

| Action | Command |
|---|---|
| Apply / preview | `bin/apply-theme`: tells the polkit prompt why, then `omarchy-theme-set <theme>` |
| Remove | `omarchy-theme-remove <theme>` |
| Install | `bin/install-theme`: only https GitHub, GitLab or Codeberg URLs, then `omarchy-theme-install <url>` |
| List | `bin/list-themes` reads `omarchy-theme-list` and each theme's `colors.toml` |
| Catalog | `bin/fetch-catalog` downloads omarchy.org/themes and caches it for a day in `~/.cache/omarchy-theme-manager` |
| Check updates | `bin/check-updates` runs `git fetch` in each git-installed theme |
| Update | `bin/update-theme` runs `git pull --ff-only`, then re-applies the theme if it is active |

Theme names and URLs are passed as single arguments, never through a shell. All text is shown as plain text.

**Network:** the plugin goes online only when you ask it to. Opening the Browse tab fetches the catalog page from omarchy.org (cached for a day) and loads card screenshots from omarchy.org. **Check updates** runs `git fetch`, and **Install** and **Update** run git.

## Dependencies

Omarchy (with the shell plugin system), `git`, `jq` and `curl`, all on a stock Omarchy install. Card screenshots need `qt6-imageformats` for WebP.

## Tests

```bash
node --test tests/
```

## License

MIT
