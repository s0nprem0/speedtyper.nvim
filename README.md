# speedtyper.nvim

Practice typing in Neovim!

> **Note:** This is a fork of the original [speedtyper.nvim](https://github.com/NStefan002/speedtyper.nvim) by
> NStefan002.
>
> Original project is licensed under GNU General Public License v3.0 (GPL-3.0). See the [LICENSE](LICENSE) file for full
> license terms.

## 📜 License

This fork is licensed under the same [GNU General Public License v3.0](LICENSE) as the original project. Modifications
and improvements are copyright (c) 2026 s0nprem0.

## 🔥 Features

- Multiple modes
  - `time` - type as many words as you can in a given time
  - `words` - type a given number of words as fast as possible
  - `custom` - paste your own text and type it
  - `rain` - improved rain mode with life system and direction control
- Vast amount of settings (see [settings](#-settings))
- Sounds when typing or making mistakes
- Customizable colors (see [contributing](#-contributing) if you want to submit your own colorscheme)
- Customizable keybindings
- Lots of different languages to choose from (both natural and programming languages)
- Support for utf-8 characters (enhanced with `nvim_strwidth`)
- Pace cursor with improved edge-case handling
- Additional stats: WPM, RWPM, accuracy, and more

## 📦 Installation

<!-- prettier-ignore -->
> [!NOTE]
> Neovim version 0.10.4 or higher is required.

> Nerd Fonts are optional, run `:SpeedtyperSettings demojify on` if you don't have them installed.

[lazy](https://github.com/folke/lazy.nvim):

```lua
return {
    "s0nprem0/speedtyper.nvim",
    branch = "v2",
    lazy = false,
}
```

<!-- prettier-ignore -->
> [!NOTE]
> No need to lazy load this plugin, it lazy loads by default.

<!-- prettier-ignore -->
> [!NOTE]
> There is no `setup` function, all configuration is done via
> `:SpeedtyperSettings` command (see below).

## 💻 Commands

- `:Speedtyper` - toggles the speedtyper window
- `:SpeedtyperSettings <option> [value]` - change settings
- `:SpeedtyperLog` - for debugging, opens the log file, **NOTE:** logging functionality is active only if `debug_mode`
  is active

## 🔧 Settings

Settings are changed via the `:SpeedtyperSettings` command. To make this process easy and fun to use, there is built-in
autocompletion for options and values. Use `:SpeedtyperSettings info <option>` to get information about a specific
option. If you don't provide a value for an option, the current value will be shown.

<details>
<summary>See completion in action</summary>

![04 02 2025 01:24](https://github.com/user-attachments/assets/ac309c4d-0a03-4b39-97b5-363dae143f8a)

---

![04 02 2025 01:25](https://github.com/user-attachments/assets/742ccf37-87a1-44bc-a937-eddffcbedc61)

---

![04 02 2025 01:26](https://github.com/user-attachments/assets/bdcdb365-3ac7-478f-b6c3-3c2e2cbdf2f8)

</details>

## 🤝 Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

We welcome contributions! Please see the contributing guide for details on how to submit bug reports, feature requests,
and pull goals.

## 🎭 Credits

- Original project: [speedtyper.nvim by NStefan002](https://github.com/NStefan002/speedtyper.nvim) — GPL v3.0
- [Sounds](https://www.kenney.nl/assets/interface-sounds)
- [Languages](https://monkeytype.com)
- This fork includes improvements from community contributions and code quality fixes

## 👀 See Also

- [typr](https://github.com/nvzone/typr)

