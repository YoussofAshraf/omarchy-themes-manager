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
omarchy plugin add https://github.com/YoussofAshraf/omarchy-themes-manager
omarchy bar put omarchy-themes-manager --section right
```

## Remove

```bash
omarchy plugin remove omarchy-themes-manager
```

Removing the plugin leaves all your themes untouched.

## How it works

Everything goes through Omarchy's own commands, so the plugin behaves exactly like the menus do:

| Action | Command |
|---|---|
| Apply / preview | `bin/apply-theme`: checks the theme exists, tells the polkit prompt why, then `omarchy-theme-set <theme>` |
| Remove | `bin/remove-theme`: checks the rules below, then `omarchy-theme-remove <theme>` |
| Install | `bin/install-theme`: only https GitHub, GitLab or Codeberg URLs, then `omarchy-theme-install <url>` |
| List | `bin/list-themes` reads `omarchy-theme-list` and each theme's `colors.toml` |
| Catalog | `bin/fetch-catalog` downloads omarchy.org/themes and caches it for a day in `~/.cache/omarchy-themes-manager` |
| Check updates | `bin/check-updates` runs `git fetch` in each git-installed theme |
| Update | `bin/update-theme` runs `git pull --ff-only`, then re-applies the theme if it is active |

Theme names and URLs are passed as single arguments, never through a shell. All text is shown as plain text.

**Network:** the plugin goes online only when you ask it to. Opening the Browse tab fetches the catalog page from omarchy.org (cached for a day) and loads card screenshots from omarchy.org. **Check updates** runs `git fetch`, and **Install** and **Update** run git.

## Security

Like every Omarchy shell plugin, this one runs unsandboxed inside the shell. Here is what it can do and how each part is limited:

- **Installing themes clones third-party git repositories** listed on omarchy.org/themes. Only `https://` URLs on GitHub, GitLab or Codeberg are accepted. Installation goes through Omarchy's own `omarchy-theme-install`, and `omarchy-theme-set` refuses to stage the files from a git-installed theme that could run code (`.lua`, terminal configs, VS Code extensions). A theme you install is still someone else's work, so install themes you trust.
- **An existing theme is never overwritten.** `omarchy-theme-install` deletes a folder with the same name before cloning, so `bin/install-theme` refuses to install when that folder already exists.
- **Removing a theme deletes its folder permanently**, including a local theme you made yourself. Built-in themes and the active theme can't be removed, and removal needs a second press.
- **Admin rights** are needed only for Omarchy's browser colour policy. They are requested through Omarchy's polkit prompt, which names this plugin; the plugin never reads or stores a password. If applying a theme needs a password on your machine, turning on live preview warns that every move may ask for it.
- **Network**: the catalog page is fetched over https only (redirects included), size- and time-limited, parsed against a fixed pattern, and cached in `~/.cache/omarchy-themes-manager` (mode 700). Card screenshots load from omarchy.org only. Nothing runs in the background.
- **Rules are enforced by the scripts, not only the buttons.** Every helper checks its input against shared rules in `bin/_rules.sh` and exits with a clear code the panel turns into a message: `2` invalid input, `3` conflict (the theme is active or already installed), `4` not found, `5` protected (built-in, customized built-in or linked theme), `6` network or git failure. Refused actions never reach Omarchy's commands; `tests/rules.test.sh` checks each rule.
- **Text** from theme folders, the catalog page and command output is always shown as plain text, and theme names and URLs are passed to commands as single arguments, never through a shell.

## Dependencies

Omarchy (with the shell plugin system), `git`, `jq` and `curl`, all on a stock Omarchy install. Card screenshots need `qt6-imageformats` for WebP.

## Tests

```bash
node --test tests/
tests/rules.test.sh
tests/install-theme.test.sh
```

## License

MIT
