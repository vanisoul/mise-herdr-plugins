# mise-herdr-plugins

以 [mise package manager plugin](https://mise.jdx.dev/package-plugin-development.html) 規格封裝的 [herdr](https://herdr.dev) 插件管理器。透過 `[bootstrap.packages]` 宣告 herdr 插件，由 mise 負責安裝、升級與清理。

實際操作全部交給 herdr 內建的 `herdr plugin` CLI，插件仍存放在 herdr 自己的 registry（`~/.config/herdr/plugins.json`），mise 不另外保存插件檔案。

## 需求

- mise 2026.12 以上（需支援 package manager plugin）
- `herdr` 需在 `PATH` 上，或列在全域 `[tools]`
- 平台：macOS、Linux

## 安裝

```toml
# ~/.config/mise/config.toml
[bootstrap.plugins]
herdr = "https://github.com/vanisoul/mise-herdr-plugins"
```

```sh
mise bootstrap plugins apply
```

或不寫入設定、直接安裝：

```sh
mise plugins install package:herdr https://github.com/vanisoul/mise-herdr-plugins
```

## 使用

套件名稱就是 `herdr plugin install` 接受的 GitHub 來源：`owner/repo`，或 monorepo 的 `owner/repo/subdir`。版本代表 Git ref（tag、branch 或 commit），對應 `--ref`。

```sh
mise bootstrap packages use -g herdr:plannotator/herdr-annotate
mise bootstrap packages use -g herdr:zenbu-labs/terminal-browser/herdr-plugin
mise bootstrap packages use -g herdr:vjeantet/herdr-palette@v0.2.2
```

對應的設定：

```toml
[bootstrap.packages]
"herdr:plannotator/herdr-annotate" = "latest"
"herdr:zenbu-labs/terminal-browser/herdr-plugin" = "latest"
"herdr:vjeantet/herdr-palette" = "v0.2.2"
```

常用指令：

```sh
mise bootstrap packages status                  # 檢查狀態（唯讀）
mise bootstrap packages apply                   # 補裝缺少或 ref 不符的插件
mise bootstrap packages upgrade                 # 更新未鎖定版本的插件
mise bootstrap packages prune --manager herdr   # 移除由 mise 安裝、且已不再宣告的插件
```

## 行為說明

| Hook | 執行的 herdr 指令 | 說明 |
| --- | --- | --- |
| `PackageInstalled` | `herdr plugin list --json` | 以 `source.owner/repo/subdir` 比對（owner/repo 不分大小寫），只讀不寫 |
| `PackageInstall` | `herdr plugin install --yes [--ref REF] SOURCE` | 安裝缺少的插件；ref 不同時以新 ref 重新安裝，herdr 會保留插件的 config 與 state |
| `PackageUpgrade` | `herdr plugin update --yes PLUGIN_ID` | 只更新本批次中未鎖定版本的插件；鎖定 ref 的插件會略過。若先前以 ref 安裝、現在改為 `latest`，會改用預設分支重新安裝 |
| `PackageUninstall` | `herdr plugin uninstall PLUGIN_ID` | 只移除 mise 交付的插件 |

- 版本比對：鎖定的版本等於安裝時的 `requested_ref`，或等於 `resolved_commit`，即視為一致；其餘情況視為版本不符並重新安裝。
- `latest` 宣告的已安裝版本顯示為插件 manifest 的 `version`。
- `--yes` 會略過 herdr 的互動式信任確認，插件的建置命令會直接執行。請只宣告你信任的來源。
- 只管理從 GitHub 安裝的插件；以 `herdr plugin link` 連結的本機插件不會被視為已安裝。

## 開發與測試

```sh
mise plugins link herdr .
mise bootstrap packages status
bash tests/run.sh
```

`tests/run.sh` 會建立獨立的 mise 目錄，並在 `PATH` 放上記錄參數的假 `herdr`（`tests/fake-herdr`），不會動到真實的 herdr 插件。
