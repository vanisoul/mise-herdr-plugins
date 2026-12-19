# mise-herdr-plugins

[![test](https://github.com/vanisoul/mise-herdr-plugins/actions/workflows/test.yml/badge.svg)](https://github.com/vanisoul/mise-herdr-plugins/actions/workflows/test.yml)

以 [mise package manager plugin](https://mise.jdx.dev/package-plugin-development.html) 規格封裝的 [herdr](https://herdr.dev) 插件管理器。透過 `[bootstrap.packages]` 宣告 herdr 插件，由 mise 負責安裝、升級與清理。

實際操作全部交給 herdr 內建的 `herdr plugin` CLI，插件仍存放在 herdr 自己的 registry（`~/.config/herdr/plugins.json`），mise 不另外保存插件檔案。

## 需求

- mise：已在 2026.12.6 測試（需支援 package manager plugin）
- herdr：已在 0.9.5 測試。`herdr` 需在 `PATH` 上，或列在全域 `[tools]`；專案層級的 `[tools]` 不會傳給 hook
- hook 只執行 `herdr`。herdr 安裝時會用 `git` clone，插件的建置命令也可能需要其他工具（例如 `bash`、`cargo`），請依各插件說明自行安裝
- 平台：macOS、Linux

## 安裝

```toml
# ~/.config/mise/config.toml
[bootstrap.plugins]
herdr = "https://github.com/vanisoul/mise-herdr-plugins#v0.1.0"
```

```sh
mise bootstrap plugins apply
```

或不寫入設定、直接安裝：

```sh
mise plugins install package:herdr 'https://github.com/vanisoul/mise-herdr-plugins#v0.1.0'
```

`#v0.1.0` 鎖定發行 tag；不加 `#` 時會取用預設分支。改用新版本時，修改 tag 後執行 `mise plugins install --force herdr`，或以 `mise plugins update herdr#<新 tag>` 更新。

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
mise bootstrap packages upgrade                 # 更新已安裝的插件；鎖定的插件會沿用原本的 ref
mise bootstrap packages prune --manager herdr   # 移除由 mise 安裝、且已不再宣告的插件
```

## 行為說明

| Hook | 執行的 herdr 指令 | 說明 |
| --- | --- | --- |
| `PackageInstalled` | `herdr plugin list --json` | 以 `source.owner/repo/subdir` 比對（owner/repo 不分大小寫），只讀不寫 |
| `PackageInstall` | `herdr plugin install --yes [--ref REF] SOURCE` | 安裝缺少的插件；ref 不同時以新 ref 重新安裝，herdr 會保留插件的 config 與 state |
| `PackageUpgrade` | `herdr plugin update --yes PLUGIN_ID`，或 `herdr plugin install --yes --ref REF SOURCE` | 只處理本批次的插件。herdr 會重新抓取安裝時記錄的 ref：未鎖定的跟著預設分支，鎖在分支的跟著該分支，鎖在 tag 或 commit 的維持不變。若實際安裝的 ref 跟鎖定值不同，改用鎖定值重新安裝 |
| `PackageUninstall` | `herdr plugin uninstall PLUGIN_ID` | 只移除 mise 交付的插件 |

- 版本比對：鎖定的版本等於安裝時的 `requested_ref`，或等於 `resolved_commit`，即視為一致；其餘情況視為版本不符並重新安裝。
- `latest` 宣告的已安裝版本顯示為插件 manifest 的 `version`。
- `--yes` 會略過 herdr 的互動式信任確認，插件的建置命令會直接執行。請只宣告你信任的來源。
- 只管理從 GitHub 安裝的插件；以 `herdr plugin link` 連結的本機插件不會被視為已安裝。herdr 不允許蓋過已連結的本機插件，請先 `herdr plugin unlink`。
- 在命令列指名套件時（例如 `mise bootstrap packages upgrade herdr:owner/repo`），mise 不會帶入設定中的鎖定版本。插件此時只會在原本的 ref 上原地更新，不會因此解除鎖定。
- 宣告改成 `latest` 時，已用某個 ref 安裝的插件會被視為已安裝，並維持原本的 ref。若要改回預設分支，請先 `herdr plugin uninstall`，再執行 `apply`。
- 同一個來源用不同拼法宣告（例如 `herdr:Owner/Repo` 與 `herdr:owner/repo`）且版本不同時，會視為設定錯誤並停止，不會依宣告順序決定最後的 ref。請每個來源只用一種拼法。
- 套件名稱格式錯誤時，該項目會顯示為 `missing`，並在 `apply` 時回報原因；同一批的其他插件仍會繼續安裝，最後整批回報失敗。

## 開發與測試

```sh
mise plugins link herdr .
mise bootstrap packages status
bash tests/run.sh
```

`tests/run.sh` 會建立獨立的 mise 目錄，並在 `PATH` 放上記錄參數的假 `herdr`（`tests/fake-herdr`），不會動到真實的 herdr 插件。

GitHub Actions 會在 macOS 與 Linux 上，分別以 README 列出的最低測試版本與最新版 mise 執行同一份測試，並每週排程執行一次。

## 授權

[MIT](LICENSE)
