# 游戏服配置与排障

以下路径均相对于游戏目录 `left4dead2/`。服务器安装、部署、VPK 校验和监控见 [Azimuth 运维文档](https://github.com/norths7ar/L4D2-Azimuth/blob/main/docs/server.md)。

## 配置与管理员命令

| 内容 | 路径 |
| --- | --- |
| 服务器名、密码与基础设置 | `cfg/server.cfg` |
| 管理员 | `addons/sourcemod/configs/admins_simple.ini` |
| 模式注册与规则 | `addons/sourcemod/configs/matchmodes.txt`、`cfg/cfgogl/<mode>/` |
| SourceMod 插件与配置 | `addons/sourcemod/plugins/`、`addons/sourcemod/configs/` |
| Stripper 插件程序 | `addons/stripper/bin/` |
| Stripper 地图规则 | `cfg/stripper/astredux/`、`cfg/stripper/zonemod/` |

`stripper_cfg_path` 选择当前模式的规则目录；只读取该目录的全图规则和地图规则，不会自动叠加默认的 `addons/stripper/` 配置。

修改已部署的管理员名单后，可在服务器控制台执行 `sm_reloadadmins`。拥有 `m`（RCON）权限的管理员可以在游戏内使用 `!restart` 或 `!restartserver`，命令后可附原因。插件广播原因后执行 `quit`；只有进程管理器配置了正常退出后自动拉起，游戏服才会重新启动。

仓库跟踪的常规配置应在仓库修改，直接修改运行目录里的副本会在下次部署时被覆盖。SQLite 数据库和 `addons/sourcemod/data/cannounce_messages.txt` 属于运行数据，在服务器上维护。

## 地图与战役菜单

`addons/sourcemod/configs/missioncycle.txt` 在仓库和运行目录中各有一份。仓库版提供官图顺序和战役译名；Azimuth 根据 `addons/` 下的 VPK 和现有菜单生成运行版，按新图、官图、旧图排列。运行版还记录最近一批新图，直到加入下一批才将它们归入旧图。仅检查地图不会改变批次。

仅调整已加载战役的顺序时，在服务器控制台执行 `sm_campaign_reload` 即可重新读取运行版菜单。这个命令不会让引擎加载新上传的 VPK。

`addons/sourcemod/configs/map_rules.cfg` 支持通过 `!mset` 在游戏内调整。Azimuth 部署时按字段合并仓库和服端的修改；同一字段发生冲突时保留服端值并报告。要让调整随仓库分发，仍需手动同步到仓库。详见[地图规则配置](configuration/map-rules.md)。

空服自动换图依赖 `sv_hibernate_when_empty 0`，防止空服休眠暂停计时。游戏内地图选择与轮换行为见[地图切换](astredux-design.md#地图切换)。

## 日志与排障

SourceMod 日志位于 `addons/sourcemod/logs/`，引擎日志位于 `logs/`。

AstRedux 在 SourceMod 日志目录按日期生成 `chat_YYYYMMDD.log`（全体和队伍聊天）和 `commands_YYYYMMDD.log`（聊天指令和玩家控制台的 SourceMod 指令）。指令参数默认脱敏，日志仅记录玩家输入，无法据此判断指令是否执行成功。插件不会自动清理旧日志。

报错时记录时间、地图、模式和操作步骤，并保留对应日志。新增地图或更新插件后，实际验证模式加载、准备开局和换图；VPK 校验通过但游戏仍缺图时，检查引擎 `maps` 输出及 Campaign Switcher 日志。

### 网络异常日志

AstRedux 平时仅在内存中采样。正式对局出现网络或服务器帧时间异常时，插件将异常前后各玩家的采样数据写入 SourceMod 日志目录下的 `network_YYYYMMDD.log`。排查卡顿时，可对照同一时刻其他玩家的记录，并查看 `hint` 列是否标有「疑似客户端卡帧」。
